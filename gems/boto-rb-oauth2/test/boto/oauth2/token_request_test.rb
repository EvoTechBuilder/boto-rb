# frozen_string_literal: true

require "test_helper"

module Boto
  module OAuth2
    class TokenRequestTest < Minitest::Test
      TOKEN_URL = "https://auth.example.com/token"
      REDIRECT_URI = "https://app.example.com/callback"
      CLIENT_ID = "app"
      SECRET = "s3cr3t-value"
      LONG_SECRET = "0123456789abcdef0123456789abcdef"
      CODE = "auth-code-123"
      TOKENS = { "access_token" => "at-1", "token_type" => "Bearer", "expires_in" => 3600 }.freeze
      FixedClock = Data.define(:now)
      Call = Data.define(:url, :form, :headers)

      # Records each post and answers with the canned status and body.
      class FakeHttp
        attr_reader :calls

        def initialize(status: 200, body: TOKENS)
          @status = status
          @body = body
          @calls = []
        end

        def post(url, form:, headers: {})
          @calls << Call.new(url:, form:, headers:)
          HttpClient::Response.new(status: @status, headers: {}, body: @body)
        end
      end

      def test_client_secret_basic_sends_the_form_encoded_id_and_secret_in_the_header
        http = FakeHttp.new
        request(http, client_id: "my app", client_secret: "s:e/c")
          .authorization_code(code: CODE, redirect_uri: REDIRECT_URI)

        header = http.calls.first.headers["authorization"]
        assert_equal "my+app:s%3Ae%2Fc", header.delete_prefix("Basic ").unpack1("m0")
        refute_includes http.calls.first.form.keys, "client_secret"
        refute_includes http.calls.first.form.keys, "client_id"
      end

      def test_client_secret_post_sends_the_id_and_secret_in_the_form
        http = FakeHttp.new
        authorize(http, token_auth: :client_secret_post)

        form = http.calls.first.form
        assert_equal [CLIENT_ID, SECRET], form.values_at("client_id", "client_secret")
        refute http.calls.first.headers.key?("authorization")
      end

      def test_none_sends_only_the_client_id
        http = FakeHttp.new
        authorize(http, token_auth: :none)

        assert_equal({ "grant_type" => "authorization_code", "code" => CODE, "redirect_uri" => REDIRECT_URI,
                       "client_id" => CLIENT_ID }, http.calls.first.form)
      end

      def test_private_key_jwt_signs_a_client_assertion_for_the_token_url
        key = OpenSSL::PKey::RSA.new(2048)
        http = FakeHttp.new
        authorize(http, token_auth: :private_key_jwt, private_key: key, private_key_id: "key-1",
                        clock: FixedClock.new(now: Time.now))

        form = http.calls.first.form
        claims, header = JWT.decode(form["client_assertion"], key.public_key, true, algorithm: "RS256")
        assert_equal "urn:ietf:params:oauth:client-assertion-type:jwt-bearer", form["client_assertion_type"]
        assert_equal "key-1", header["kid"]
        assert_equal [CLIENT_ID, CLIENT_ID, TOKEN_URL], [claims["iss"], claims["sub"], claims["aud"]]
        assert_equal 60, claims["exp"] - claims["iat"]
        refute form.key?("client_secret")
      end

      def test_client_secret_jwt_signs_an_assertion_with_the_secret
        http = FakeHttp.new
        authorize(http, token_auth: :client_secret_jwt, client_secret: LONG_SECRET, clock: FixedClock.new(now: epoch))

        form = http.calls.first.form
        claims, header = JWT.decode(form["client_assertion"], LONG_SECRET, true, algorithm: "HS256")
        assert_equal "urn:ietf:params:oauth:client-assertion-type:jwt-bearer", form["client_assertion_type"]
        assert_equal "HS256", header["alg"]
        assert_equal [CLIENT_ID, CLIENT_ID, TOKEN_URL], [claims["iss"], claims["sub"], claims["aud"]]
        assert_equal [epoch.to_i, epoch.to_i + 60], [claims["iat"], claims["exp"]]
        refute_empty claims["jti"]
        refute form.key?("client_secret")
        refute http.calls.first.headers.key?("authorization")
      end

      def test_client_secret_jwt_refuses_a_secret_under_32_bytes
        error = assert_raises(ArgumentError) do
          request(FakeHttp.new, token_auth: :client_secret_jwt, client_secret: "short-secret")
        end

        assert_includes error.message, "32 bytes"
        refute_includes error.message, "short-secret"
      end

      def test_client_secret_jwt_needs_a_secret
        assert_raises(ArgumentError) { request(FakeHttp.new, token_auth: :client_secret_jwt, client_secret: nil) }
      end

      def test_bearer_token_type_is_accepted_in_any_case
        %w[Bearer bearer BEARER].each do |token_type|
          tokens = authorize(FakeHttp.new(body: TOKENS.merge("token_type" => token_type)))

          assert_equal token_type, tokens.token_type
        end
      end

      def test_other_or_missing_token_type_is_an_invalid_body
        [TOKENS.merge("token_type" => "mac"), TOKENS.except("token_type")].each do |body|
          error = assert_raises(InvalidBody) { authorize(FakeHttp.new(body:)) }

          assert_equal TokenRequest::TOKEN_TYPE_MESSAGE, error.message
        end
      end

      def test_client_credentials_sends_the_joined_scopes
        http = FakeHttp.new
        request(http).client_credentials(scopes: %w[read write])

        assert_equal ["client_credentials", "read write"], http.calls.first.form.values_at("grant_type", "scope")
      end

      def test_token_params_are_added_to_the_form
        http = FakeHttp.new
        authorize(http, token_auth: :none, token_params: { resource: "https://api.example.com" })

        assert_equal "https://api.example.com", http.calls.first.form["resource"]
      end

      def test_token_params_cannot_set_a_protocol_parameter
        %i[grant_type code client_id].each do |name|
          error = assert_raises(ArgumentError) { request(FakeHttp.new, token_params: { name => "x" }) }
          assert_includes error.message, name.to_s
        end
      end

      def test_token_headers_cannot_replace_the_authorization_or_content_type
        assert_raises(ArgumentError) { request(FakeHttp.new, token_headers: { "Authorization" => "x" }) }
        assert_raises(ArgumentError) { request(FakeHttp.new, token_headers: { "content-type" => "x" }) }
      end

      def test_token_headers_are_sent_with_the_request
        http = FakeHttp.new
        authorize(http, token_headers: { "X-Trace" => "abc" })

        assert_equal "abc", http.calls.first.headers["X-Trace"]
      end

      def test_missing_secret_or_key_is_refused_on_build
        assert_raises(ArgumentError) { request(FakeHttp.new, client_secret: nil) }
        assert_raises(ArgumentError) { request(FakeHttp.new, token_auth: :private_key_jwt, private_key: "pem") }
        assert_raises(ArgumentError) { request(FakeHttp.new, token_auth: :bogus) }
      end

      def test_provider_error_becomes_token_error_with_only_the_code
        body = { "error" => "invalid_grant", "error_description" => "code #{CODE} and secret #{SECRET} were wrong" }
        error = assert_raises(TokenError) { authorize(FakeHttp.new(status: 400, body:)) }

        assert_equal "provider refused the token request: invalid_grant", error.message
        refute_includes error.message, SECRET
        refute_includes error.message, CODE
      end

      def test_error_code_that_is_not_a_plain_word_is_left_out
        error = assert_raises(TokenError) { authorize(FakeHttp.new(status: 400, body: { "error" => SECRET })) }

        assert_equal "provider refused the token request (status 400)", error.message
        refute_includes error.message, SECRET
      end

      def test_unreadable_error_body_is_reported_by_status_only
        body = "client_secret=#{SECRET}&code=#{CODE}"
        error = assert_raises(TokenError) { authorize(FakeHttp.new(status: 500, body:)) }

        assert_equal "provider refused the token request (status 500)", error.message
        refute_includes error.message, SECRET
        refute_includes error.message, CODE
      end

      def test_form_response_is_decoded
        body = "access_token=at-1&token_type=bearer&expires_in=3600&scope=read"
        tokens = authorize(FakeHttp.new(body:), token_response: :form, clock: FixedClock.new(now: epoch))

        assert_equal %w[at-1 bearer read], [tokens.access_token, tokens.token_type, tokens.scope]
        assert_equal epoch + 3600, tokens.expires_at
      end

      def test_expires_in_becomes_expires_at
        tokens = authorize(FakeHttp.new, clock: FixedClock.new(now: epoch))

        assert_equal epoch + 3600, tokens.expires_at
      end

      def test_missing_expires_in_leaves_expires_at_nil
        body = { "access_token" => "at-1", "token_type" => "Bearer" }
        tokens = authorize(FakeHttp.new(body:), clock: FixedClock.new(now: epoch))

        assert_nil tokens.expires_at
      end

      def test_success_without_an_access_token_is_an_invalid_body
        assert_raises(InvalidBody) { authorize(FakeHttp.new(body: { "token_type" => "Bearer" })) }
      end

      def test_tokens_inspect_hides_the_access_token
        tokens = authorize(FakeHttp.new)

        refute_includes tokens.inspect, "at-1"
        refute_includes tokens.to_s, "at-1"
      end

      def test_authorization_code_sends_the_verifier_when_given
        http = FakeHttp.new
        request(http, token_auth: :none)
          .authorization_code(code: CODE, redirect_uri: REDIRECT_URI, code_verifier: "ver")

        form = http.calls.first.form
        assert_equal ["authorization_code", CODE, "ver"], form.values_at("grant_type", "code", "code_verifier")
        assert_equal TOKEN_URL, http.calls.first.url
      end

      def test_refresh_sends_the_refresh_token_grant_and_reads_the_new_tokens
        http = FakeHttp.new(body: TOKENS.merge("refresh_token" => "rt-2"))

        tokens = request(http).refresh(refresh_token: "rt-1")

        form = http.calls.first.form
        assert_equal({ "grant_type" => "refresh_token", "refresh_token" => "rt-1" },
                     form.slice("grant_type", "refresh_token"))
        assert_equal "at-1", tokens.access_token
        assert_equal "rt-2", tokens.refresh_token
      end

      def test_refresh_without_a_new_refresh_token_leaves_it_nil
        tokens = request(FakeHttp.new).refresh(refresh_token: "rt-1")

        assert_nil tokens.refresh_token
      end

      def test_token_params_cannot_set_the_refresh_token
        error = assert_raises(ArgumentError) do
          request(FakeHttp.new, token_params: { refresh_token: "other" })
        end

        assert_match(/refresh_token/, error.message)
      end

      private

      def epoch = Time.at(1_800_000_000).utc

      def request(http, **)
        TokenRequest.new(client_id: CLIENT_ID, client_secret: SECRET, token_url: TOKEN_URL, http:, **)
      end

      def authorize(http, **)
        request(http, **).authorization_code(code: CODE, redirect_uri: REDIRECT_URI)
      end
    end
  end
end
