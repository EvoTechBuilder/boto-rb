# frozen_string_literal: true

require "digest"
require "rack/mock_request"
require "rack/utils"
require "test_helper"

module Boto
  module OAuth2
    class AuthorizationTest < Minitest::Test
      CLIENT_ID = "painel"
      CLIENT_SECRET = "client-secret"
      REDIRECT_URI = "https://painel.example.com/callback"
      PROVIDER = "acme"
      SESSION_KEY = "boto.oauth2"
      STATE_TTL = 300
      START_TIME = 1_000
      AUTHORIZE_URL = Testing::FakeServer::AUTHORIZE_URL

      def setup
        @fake = Testing::FakeServer.new(client_id: CLIENT_ID, client_secret: CLIENT_SECRET, redirect_uri: REDIRECT_URI)
        @clock = Struct.new(:now).new(Time.at(START_TIME))
        @token_request = TokenRequest.new(client_id: CLIENT_ID, client_secret: CLIENT_SECRET,
                                          token_url: Testing::FakeServer::TOKEN_URL, http: @fake.transport,
                                          clock: @clock)
        @session = {}
      end

      def test_start_builds_the_authorization_url_with_pkce
        url = authorization.start(@session).to_s
        query = query_of(url)

        assert url.start_with?("#{AUTHORIZE_URL}?")
        assert_equal ["code", CLIENT_ID, REDIRECT_URI, "S256"],
                     query.values_at("response_type", "client_id", "redirect_uri", "code_challenge_method")
        assert_equal s256(pending["code_verifier"]), query["code_challenge"]
      end

      def test_discard_ends_the_pending_login
        authorization.start(@session)
        authorization.discard(@session)

        assert_empty @session
      end

      def test_start_returns_an_external_url_for_redirect_to
        assert_kind_of ExternalUrl, authorization.start(@session)
      end

      def test_pkce_plain_sends_the_verifier_as_the_challenge
        query = query_of(authorization(pkce: :plain).start(@session).to_s)

        assert_equal [pending["code_verifier"], "plain"], query.values_at("code_challenge", "code_challenge_method")
      end

      def test_pkce_disabled_sends_no_challenge_and_keeps_no_verifier
        query = query_of(authorization(pkce: false).start(@session).to_s)

        refute query.key?("code_challenge")
        refute query.key?("code_challenge_method")
        assert_nil pending["code_verifier"]
      end

      def test_scopes_join_with_the_separator
        query = query_of(authorization(scopes: %w[openid email], scope_separator: ",").start(@session).to_s)

        assert_equal "openid,email", query["scope"]
      end

      def test_offline_access_asks_for_consent_without_a_prompt
        from_provider = query_of(authorization(scopes: %w[openid offline_access]).start(@session).to_s)
        from_request = query_of(authorization.start(@session, request: AuthorizationRequest.new(
          scopes: %w[openid offline_access]
        )).to_s)

        assert_equal %w[consent consent], [from_provider["prompt"], from_request["prompt"]]
      end

      def test_offline_access_keeps_the_given_prompt
        request = AuthorizationRequest.new(scopes: %w[openid offline_access], prompt: "login")

        assert_equal "login", query_of(authorization.start(@session, request:).to_s)["prompt"]
      end

      def test_response_mode_and_params_reach_the_url
        auth = authorization(response_mode: "form_post", params: { "prompt" => "login" })
        query = query_of(auth.start(@session).to_s)

        assert_equal %w[form_post login], query.values_at("response_mode", "prompt")
      end

      def test_params_cannot_set_protocol_names
        %w[state nonce code_challenge client_id].each do |name|
          assert_raises(ArgumentError) { authorization(params: { name => "x" }) }
        end
      end

      def test_extra_params_cannot_replace_the_generated_ones
        assert_raises(ArgumentError) { authorization.start(@session, extra_params: { "state" => "x" }) }
      end

      def test_extra_params_and_extra_state_reach_the_url_and_the_session
        url = authorization.start(@session, extra_params: { "nonce" => "n-1" }, extra_state: { "nonce" => "n-1" })

        assert_equal "n-1", query_of(url.to_s)["nonce"]
        assert_equal({ "nonce" => "n-1" }, pending["extra_state"])
      end

      def test_return_to_keeps_a_local_path
        authorization.start(@session, return_to: "/painel/pedidos?x=1")

        assert_equal "/painel/pedidos?x=1", pending["return_to"]
      end

      def test_return_to_outside_the_site_falls_back_to_the_default
        targets = ["https://evil.example", "//evil.example", "/\\evil.example", "/\t/evil.example", "painel", nil]
        targets.each do |target|
          authorization(return_to_default: "/inicio").start(@session, return_to: target)

          assert_equal "/inicio", pending["return_to"], "accepted #{target.inspect}"
        end
      end

      def test_return_to_default_must_be_a_local_path
        assert_raises(ArgumentError) { authorization(return_to_default: "https://evil.example") }
      end

      def test_complete_exchanges_the_code_and_returns_the_tokens_and_return_to
        params = login(return_to: "/painel")
        completion = authorization.complete(@session, params)

        refute_nil completion.tokens.access_token
        assert_equal "/painel", completion.return_to
        assert_nil @session[SESSION_KEY]
      end

      def test_complete_works_with_plain_pkce
        params = login(authorization(pkce: :plain))

        assert_equal "Bearer", authorization(pkce: :plain).complete(@session, params).tokens.token_type
      end

      def test_complete_returns_the_extra_state
        params = login(extra_state: { "nonce" => "n-1" })

        assert_equal({ "nonce" => "n-1" }, authorization.complete(@session, params).extra_state)
      end

      def test_state_is_single_use
        params = login
        authorization.complete(@session, params)

        assert_raises(LoginError) { authorization.complete(@session, params) }
      end

      def test_missing_state_is_refused
        params = login

        assert_raises(LoginError) { authorization.complete(@session, params.except("state")) }
      end

      def test_forged_state_is_refused
        params = login

        assert_raises(LoginError) { authorization.complete(@session, params.merge("state" => "forged")) }
      end

      def test_expired_state_is_refused
        params = login
        @clock.now = Time.at(START_TIME + STATE_TTL + 1)

        assert_raises(LoginError) { authorization.complete(@session, params) }
      end

      def test_state_from_another_provider_is_refused
        params = login(authorization(provider: "other"))

        assert_raises(LoginError) { authorization.complete(@session, params) }
      end

      def test_callback_without_a_pending_login_is_refused
        assert_raises(LoginError) { authorization.complete({}, { "state" => "x", "code" => "y" }) }
      end

      def test_provider_error_becomes_a_login_error_without_echoing_the_description
        auth = authorization
        url = auth.start(@session).to_s
        @fake.fail_next(:authorize, "access_denied")
        params = approve(url)

        error = assert_raises(LoginError) { auth.complete(@session, params) }
        assert_equal "provider refused the login: access_denied", error.message
      end

      def test_unexpected_error_code_is_not_echoed
        authorization.start(@session)

        error = assert_raises(LoginError) do
          authorization.complete(@session, { "state" => pending["state"], "error" => "<b>x</b>" })
        end
        assert_equal "provider refused the login: unknown", error.message
      end

      def test_callback_without_code_is_refused
        authorization.start(@session)

        assert_raises(LoginError) { authorization.complete(@session, { "state" => pending["state"] }) }
      end

      def test_wrong_code_verifier_is_refused_by_the_provider
        params = login
        pending["code_verifier"] = "wrong-verifier-wrong-verifier-wrong-verifier"

        assert_raises(LoginError) { authorization.complete(@session, params) }
      end

      def test_provider_token_error_is_a_login_error_that_answers_401_without_detail
        params = login
        @fake.fail_next(:token, "invalid_grant")

        error = assert_raises(LoginError) { authorization.complete(@session, params) }
        assert_includes error.message, "invalid_grant"
        assert_equal 401, error.status
        refute_includes error.to_response[2].join, "invalid_grant"
      end

      def test_request_parameters_reach_the_url_and_win_over_the_provider_params
        auth = authorization(params: { "prompt" => "none", "login_hint" => "provider" })
        request = AuthorizationRequest.new(prompt: "login", login_hint: "ana")
        query = query_of(auth.start(@session, request: request).to_s)

        assert_equal %w[login ana], query.values_at("prompt", "login_hint")
      end

      def test_request_scopes_replace_the_provider_scopes
        auth = authorization(scopes: %w[openid])

        request = AuthorizationRequest.new(scopes: %w[openid email])

        assert_equal "openid email", query_of(auth.start(@session, request: request).to_s)["scope"]
        assert_equal "openid", query_of(auth.start(@session).to_s)["scope"]
      end

      def test_protocol_parameters_are_not_replaced_by_the_request
        request = AuthorizationRequest.new(prompt: "login", scopes: %w[openid])
        query = query_of(authorization.start(@session, request: request).to_s)

        assert_equal [CLIENT_ID, pending["state"]], query.values_at("client_id", "state")
        assert_equal s256(pending["code_verifier"]), query["code_challenge"]
      end

      def test_requirements_are_kept_in_the_state_and_returned_by_complete
        request = AuthorizationRequest.new(max_age: 300, acr_values: %w[urn:loja:mfa])
        params = login(request: request)

        assert_equal({ "max_age" => 300, "acr_values" => %w[urn:loja:mfa] }, pending["requirements"])
        assert_equal pending["requirements"], authorization.complete(@session, params).requirements
      end

      def test_completion_requirements_are_empty_without_a_request
        assert_equal({}, authorization.complete(@session, login).requirements)
      end

      def test_provider_error_raises_provider_error_with_code_and_return_to
        auth = authorization
        url = auth.start(@session, return_to: "/painel").to_s
        @fake.fail_next(:authorize, "access_denied")

        error = assert_raises(ProviderError) { auth.complete(@session, approve(url)) }
        assert_equal ["access_denied", "/painel"], [error.code, error.return_to]
        assert_equal 401, error.status
      end

      def test_provider_error_with_an_unexpected_code_has_no_code
        authorization.start(@session)

        error = assert_raises(ProviderError) do
          authorization.complete(@session, { "state" => pending["state"], "error" => "<b>x</b>" })
        end
        assert_nil error.code
      end

      def test_provider_error_with_a_wrong_state_stays_a_plain_login_error
        params = login.merge("error" => "access_denied", "state" => "forged")

        error = assert_raises(LoginError) { authorization.complete(@session, params) }
        refute_kind_of ProviderError, error
      end

      private

      def authorization(**)
        Authorization.new(provider: PROVIDER, authorize_url: AUTHORIZE_URL, client_id: CLIENT_ID,
                          redirect_uri: REDIRECT_URI, token_request: @token_request, clock: @clock, **)
      end

      def pending = @session[SESSION_KEY]

      # Starts a login and plays the browser: the callback params the provider sends back.
      def login(auth = authorization, **)
        approve(auth.start(@session, **).to_s)
      end

      # The provider's redirect to the callback, read from its Location header.
      def approve(url)
        location = Rack::MockRequest.new(@fake).get(url).headers["location"]
        query_of(location)
      end

      def query_of(url) = Rack::Utils.parse_query(URI(url).query)

      def s256(verifier) = Digest::SHA256.base64digest(verifier).tr("+/", "-_").delete("=")
    end
  end
end
