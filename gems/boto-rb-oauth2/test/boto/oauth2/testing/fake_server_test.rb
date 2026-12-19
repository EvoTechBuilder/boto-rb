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

        def test_authorize_records_the_query_it_received
          authorize(state: "s-2")

          assert_equal CLIENT_ID, @fake.last_authorization_params["client_id"]
          assert_equal "s-2", @fake.last_authorization_params["state"]
        end

        def test_failed_authorization_redirects_with_the_error_and_state_and_no_code
          @fake.fail_next(:authorize, "login_required")
          params = authorize(state: "s-3")

          assert_equal %w[login_required s-3], [params["error"], params["state"]]
          refute params.key?("code")
        end

        def test_token_reply_carries_the_token_type_it_was_set_to
          @fake.answer_token_type("DPoP")

          assert_equal "DPoP", JSON.parse(exchange(authorize_code).body)["token_type"]
        end

        def test_token_reply_leaves_out_a_token_type_set_to_nil
          @fake.answer_token_type(nil)

          refute JSON.parse(exchange(authorize_code).body).key?("token_type")
        end

        def test_unknown_path_is_not_found
          assert_equal 404, Rack::MockRequest.new(@fake).get("/nada").status
        end

        def test_served_api_answers_a_bearer_token_the_server_issued
          @fake.serve_api("/user", { "id" => 1 })
          token = @fake.issue_access_token
          response = @transport.get("https://api.example.com/user", headers: { "authorization" => "Bearer #{token}" })

          assert_equal 200, response.status
          assert_equal({ "id" => 1 }, response.body)
        end

        def test_served_api_refuses_a_missing_or_unknown_token
          @fake.serve_api("/user", { "id" => 1 })

          assert_equal 401, @transport.get("https://api.example.com/user").status
          forged = { "authorization" => "Bearer nope" }

          assert_equal 401, @transport.get("https://api.example.com/user", headers: forged).status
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

        def authorize_code = authorize(state: "s").fetch("code")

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
