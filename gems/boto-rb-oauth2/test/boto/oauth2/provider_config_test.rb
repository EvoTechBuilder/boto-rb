# frozen_string_literal: true

require "test_helper"

module Boto
  module OAuth2
    class ProviderConfigTest < Minitest::Test
      PROVIDER = :idp
      CLIENT_ID = "painel"
      CLIENT_SECRET = "shh"
      REDIRECT_URI = "https://painel.example.com/callback"
      ENV_NAME = "production"
      PROFILE = Class.new(Profile) do
        issuer "https://idp.example"
        hosts "api.example.com"
      end
      OAUTH2 = { authorize_url: "https://idp.example/authorize", token_url: "https://idp.example/token",
                 profile: PROFILE }.freeze

      def test_load_builds_the_authorization_the_token_request_and_the_profile
        loaded = build.load!

        assert_kind_of Authorization, loaded.authorization
        assert_kind_of TokenRequest, loaded.token_request
        assert_kind_of PROFILE, loaded.profile
      end

      def test_defaults_apply_when_the_options_are_left_out
        url = build.load!.authorization.start({}).to_s

        assert_includes url, "code_challenge_method=S256"
        assert_includes url, "redirect_uri=#{URI.encode_www_form_component(REDIRECT_URI)}"
        assert_nil build.revocation_url
      end

      def test_a_secret_lambda_is_read_only_at_load
        reads = 0
        secret = lambda do
          reads += 1
          CLIENT_SECRET
        end
        config = build(client_secret: secret)

        assert_equal 0, reads
        config.load!
        assert_equal 1, reads
      end

      def test_unknown_common_option_is_named
        error = assert_raises(ArgumentError) { build(bogus: 1) }

        assert_includes error.message, "bogus"
      end

      def test_unknown_oauth2_option_is_named
        error = assert_raises(ArgumentError) { build(oauth2: OAUTH2.merge(bogus: 1)) }

        assert_includes error.message, "bogus"
      end

      def test_missing_required_oauth2_option_is_named
        error = assert_raises(ArgumentError) { build(oauth2: OAUTH2.except(:authorize_url)) }

        assert_includes error.message, "authorize_url is required"
      end

      def test_missing_client_id_is_named
        error = assert_raises(ArgumentError) { build(client_id: nil) }

        assert_includes error.message, "client_id is required"
      end

      def test_missing_profile_is_named
        error = assert_raises(ArgumentError) { build(oauth2: OAUTH2.except(:profile)) }

        assert_includes error.message, "profile is required"
      end

      def test_profile_must_subclass_profile
        error = assert_raises(ArgumentError) { build(oauth2: OAUTH2.merge(profile: String)) }

        assert_includes error.message, "profile has an invalid value"
      end

      def test_profile_must_declare_an_issuer
        profile = Class.new(Profile) { hosts "api.example.com" }

        error = assert_raises(ArgumentError) { build(oauth2: OAUTH2.merge(profile:)) }

        assert_includes error.message, "profile must declare issuer"
      end

      def test_profile_must_declare_hosts
        profile = Class.new(Profile) { issuer "https://idp.example" }

        error = assert_raises(ArgumentError) { build(oauth2: OAUTH2.merge(profile:)) }

        assert_includes error.message, "profile must declare hosts"
      end

      def test_plain_http_is_refused_outside_development
        error = assert_raises(ArgumentError) { build(oauth2: OAUTH2.merge(token_url: "http://idp.example/token")) }

        assert_includes error.message, "token_url must use https"
      end

      def test_plain_http_to_localhost_is_allowed_in_development
        config = build(env_name: "development", oauth2: OAUTH2.merge(token_url: "http://localhost:9/token"))

        assert_predicate config, :frozen?
      end

      def test_a_url_that_is_not_a_url_is_named
        error = assert_raises(ArgumentError) { build(oauth2: OAUTH2.merge(token_url: "not a url")) }

        assert_includes error.message, "token_url has an invalid value"
      end

      def test_allow_http_must_be_true_false_or_nil
        error = assert_raises(ArgumentError) { build(allow_http: "yes") }

        assert_includes error.message, "allow_http has an invalid value"
      end

      def test_params_cannot_set_a_protocol_parameter
        error = assert_raises(ArgumentError) { build(params: { "state" => "x" }) }

        assert_includes error.message, "params cannot set state"
      end

      def test_token_params_cannot_set_a_protocol_parameter
        error = assert_raises(ArgumentError) { build(token_params: { "grant_type" => "x" }) }

        assert_includes error.message, "token_params cannot set grant_type"
      end

      def test_token_headers_cannot_set_authorization
        error = assert_raises(ArgumentError) { build(oauth2: OAUTH2.merge(token_headers: { "Authorization" => "x" })) }

        assert_includes error.message, "token_headers cannot set authorization"
      end

      def test_basic_auth_needs_a_client_secret
        error = assert_raises(ArgumentError) { build(client_secret: nil) }

        assert_includes error.message, "client_secret_basic needs client_secret"
      end

      def test_private_key_jwt_needs_a_private_key
        error = assert_raises(ArgumentError) { build(token_auth: :private_key_jwt, client_secret: nil) }

        assert_includes error.message, "private_key_jwt needs private_key"
      end

      def test_pkce_must_be_a_known_kind
        error = assert_raises(ArgumentError) { build(pkce: :none) }

        assert_includes error.message, "pkce has an invalid value"
      end

      def test_scopes_must_be_a_list_of_names
        error = assert_raises(ArgumentError) { build(scopes: "openid") }

        assert_includes error.message, "scopes has an invalid value"
      end

      def test_the_config_is_frozen
        assert_predicate build, :frozen?
      end

      def test_the_pending_login_waits_under_the_given_session_key
        session = {}
        config = ProviderConfig.new(provider: PROVIDER,
                                    options: { client_id: CLIENT_ID, client_secret: CLIENT_SECRET, oauth2: OAUTH2 },
                                    default_redirect_uri: REDIRECT_URI, env_name: ENV_NAME,
                                    session_key: "boto.oidc.flow.idp")

        config.load!.authorization.start(session)

        assert_equal ["boto.oidc.flow.idp"], session.keys
      end

      def test_return_to_default_is_the_one_a_start_without_return_to_keeps
        session = {}
        config = ProviderConfig.new(provider: PROVIDER,
                                    options: { client_id: CLIENT_ID, client_secret: CLIENT_SECRET, oauth2: OAUTH2 },
                                    default_redirect_uri: REDIRECT_URI, env_name: ENV_NAME,
                                    return_to_default: "/home")

        config.load!.authorization.start(session)

        assert_equal "/home", session.fetch(Authorization::DEFAULT_SESSION_KEY)["return_to"]
      end

      private

      def build(env_name: ENV_NAME, **changes)
        options = { client_id: CLIENT_ID, client_secret: CLIENT_SECRET, oauth2: OAUTH2 }.merge(changes)
        ProviderConfig.new(provider: PROVIDER, options:, default_redirect_uri: REDIRECT_URI, env_name:)
      end
    end
  end
end
