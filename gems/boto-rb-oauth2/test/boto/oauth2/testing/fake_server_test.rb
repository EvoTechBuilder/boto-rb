# frozen_string_literal: true

require "json"
require "rack/mock_request"
require "rack/utils"
require "test_helper"

module Boto
  module OAuth2
    module Testing
      class FakeServerTest < Minitest::Test
        CLIENT_ID = "painel"
        CLIENT_SECRET = "client-secret"
        REDIRECT_URI = "https://painel.example.com/callback"

        def setup
          @fake = FakeServer.new(client_id: CLIENT_ID, client_secret: CLIENT_SECRET, redirect_uri: REDIRECT_URI)
          @transport = @fake.transport
        end

        def test_authorize_redirects_with_a_code_and_the_state
          params = authorize(state: "s-1")

          assert_equal "s-1", params["state"]
          refute_empty params["code"]
        end

        def test_authorize_refuses_an_unregistered_redirect_uri
          response = Rack::MockRequest.new(@fake).get("#{FakeServer::AUTHORIZE_URL}?#{authorize_query(redirect_uri: 'https://evil.example')}")

          assert_equal 400, response.status
        end

        def test_code_is_single_use
          code = authorize(state: "s").fetch("code")

          assert_equal 200, exchange(code).status
          assert_equal "invalid_grant", JSON.parse(exchange(code).body)["error"]
        end

        def test_wrong_client_secret_is_refused
          code = authorize(state: "s").fetch("code")

          response = @transport.post(FakeServer::TOKEN_URL, form: token_form(code, "client_secret" => "wrong"))

          assert_equal "invalid_client", JSON.parse(response.body)["error"]
        end

        def test_fail_next_answers_one_error_and_then_works_again
          @fake.fail_next(:token, "invalid_grant")
          code = authorize(state: "s").fetch("code")

          assert_equal "invalid_grant", JSON.parse(exchange(code).body)["error"]
          assert_equal 200, exchange(authorize(state: "s").fetch("code")).status
        end

        def test_unknown_path_is_not_found
          assert_equal 404, Rack::MockRequest.new(@fake).get("/nada").status
        end

        private

        def authorize(state:)
          response = Rack::MockRequest.new(@fake).get("#{FakeServer::AUTHORIZE_URL}?#{authorize_query(state: state)}")
          Rack::Utils.parse_query(URI(response.headers["location"]).query)
        end

        def authorize_query(state: "s", redirect_uri: REDIRECT_URI)
          URI.encode_www_form("response_type" => "code", "client_id" => CLIENT_ID, "redirect_uri" => redirect_uri,
                              "state" => state)
        end

        def exchange(code)
          @transport.post(FakeServer::TOKEN_URL, form: token_form(code))
        end

        def token_form(code, overrides = {})
          { "grant_type" => "authorization_code", "code" => code, "redirect_uri" => REDIRECT_URI,
            "client_id" => CLIENT_ID, "client_secret" => CLIENT_SECRET }.merge(overrides)
        end
      end
    end
  end
end
