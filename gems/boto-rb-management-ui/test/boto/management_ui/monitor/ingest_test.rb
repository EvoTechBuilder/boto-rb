# frozen_string_literal: true

require "test_helper"
require "json"
require "rack/mock"
require "zlib"
require_relative "batch_fixture"

module Boto
  module ManagementUi
    module Monitor
      class IngestTest < Minitest::Test
        TOKEN = "secret-token"
        PATH = "/ingest"
        NOW = Time.utc(2026, 12, 1, 14, 0, 10)
        MAX_BYTES = 2048

        def setup
          @store = MemoryStore.new(clock: Struct.new(:now).new(NOW))
          @app = Ingest.new(store: @store, token: TOKEN, max_bytes: MAX_BYTES, clock: Struct.new(:now).new(NOW))
        end

        def test_a_batch_forwarded_for_a_public_address_is_forbidden
          [{ "HTTP_X_FORWARDED_FOR" => "10.0.0.2, 203.0.113.7" }, { "HTTP_FORWARDED" => 'for="[2001:db8::1]:443"' }]
            .each do |headers|
              response = post(JSON.generate(BatchFixture.batch), auth.merge(headers))

              assert_equal 403, response.status
              assert_match(/public proxy/, JSON.parse(response.body)["error"])
            end
          assert_empty @store.services
        end

        def test_a_batch_forwarded_inside_the_network_or_with_public_on_is_accepted
          assert_equal 202,
                       post(JSON.generate(BatchFixture.batch),
                            auth.merge("HTTP_X_FORWARDED_FOR" => "10.0.0.2, 192.168.1.4")).status

          app = Ingest.new(store: @store, token: TOKEN, clock: Struct.new(:now).new(NOW), public: true)
          response = Rack::MockRequest.new(app).post(PATH, input: JSON.generate(BatchFixture.batch),
                                                           **auth.merge("HTTP_X_FORWARDED_FOR" => "203.0.113.7"))

          assert_equal 202, response.status
        end

        def test_missing_authorization_is_unauthorized
          response = post(valid_json)

          assert_equal 401, response.status
          assert_equal "unauthorized", error_of(response)
          assert_equal "Bearer realm=\"boto-monitor\"", response.headers["www-authenticate"]
          assert_empty @store.services
        end

        def test_wrong_token_is_unauthorized
          assert_equal 401, post(valid_json, auth("Bearer wrong-token")).status
          assert_equal 401, post(valid_json, auth("Bearer secret-token-extra")).status
          assert_equal 401, post(valid_json, auth("Bearer secret-toke")).status
          assert_equal 401, post(valid_json, auth("Basic #{TOKEN}")).status
          assert_empty @store.services
        end

        def test_get_is_not_allowed_with_allow_header
          response = Rack::MockRequest.new(@app).get(PATH, auth)

          assert_equal 405, response.status
          assert_equal "POST", response.headers["allow"]
        end

        def test_raw_body_over_the_limit_is_too_large
          response = post("x" * (MAX_BYTES + 1), auth)

          assert_equal 413, response.status
          assert_equal "payload too large", error_of(response)
        end

        def test_gzip_body_that_inflates_over_the_limit_is_too_large
          bomb = Zlib.gzip(" " * (MAX_BYTES * 4))

          response = post(bomb, auth(content_encoding: "gzip"))

          assert_equal 413, response.status
        end

        def test_invalid_json_is_bad_request
          response = post("{nope", auth)

          assert_equal 400, response.status
          assert_equal "body is not valid JSON or gzip", error_of(response)
        end

        def test_invalid_gzip_is_bad_request
          response = post("not gzip", auth(content_encoding: "gzip"))

          assert_equal 400, response.status
        end

        def test_invalid_batch_is_bad_request_with_the_reason
          batch = BatchFixture.batch("version" => 2)

          response = post(JSON.generate(batch), auth)

          assert_equal 400, response.status
          assert_match(/version/, error_of(response))
          assert_empty @store.services
        end

        def test_valid_batch_is_accepted_and_stored
          response = post(valid_json, auth)

          assert_equal 202, response.status
          assert_equal "", response.body
          assert_equal ["pedidos"], @store.services
        end

        def test_gzip_batch_is_accepted
          response = post(Zlib.gzip(valid_json), auth(content_encoding: "gzip"))

          assert_equal 202, response.status
          assert_equal ["pedidos"], @store.services
        end

        def test_no_token_accepts_without_authorization
          app = Ingest.new(store: @store, token: nil)

          response = Rack::MockRequest.new(app).post(PATH, input: valid_json)

          assert_equal 202, response.status
        end

        def test_zero_queue_limit_refuses_with_too_many_requests
          app = Ingest.new(store: @store, token: TOKEN, queue_limit: 0)

          response = Rack::MockRequest.new(app).post(PATH, input: valid_json, **auth)

          assert_equal 429, response.status
          assert_empty @store.services
        end

        def test_the_reply_carries_the_requests_of_a_batch_that_takes_them
          @store.request_job_action("pedidos", 42, "retry", "ana", now: NOW)
          response = reply(batch_json(takes_actions: true), auth)

          assert_equal 202, response.status
          assert_equal "application/json", response.headers["content-type"]
          assert_equal [{ "id" => 1, "job_id" => 42, "action" => "retry", "user" => "ana" }],
                       JSON.parse(response.body).fetch("actions")
        end

        def test_a_batch_that_does_not_take_the_requests_gets_an_empty_reply_and_keeps_them
          @store.request_job_action("pedidos", 42, "retry", "ana", now: NOW)

          assert_equal "", reply(batch_json(takes_actions: false), auth).body
          assert_equal 1, @store.take_job_actions("pedidos", now: NOW).size
        end

        def test_a_batch_whose_panel_refuses_actions_gets_an_empty_reply
          @store.request_job_action("pedidos", 42, "retry", "ana", now: NOW)

          assert_equal "", reply(batch_json(takes_actions: true, panel_actions: false), auth).body
        end

        def test_two_batches_in_a_row_do_not_get_the_same_request
          @store.request_job_action("pedidos", 42, "retry", "ana", now: NOW)
          first = JSON.parse(reply(batch_json(takes_actions: true), auth).body).fetch("actions")
          second = reply(batch_json(takes_actions: true), auth)

          assert_equal 1, first.size
          assert_equal "", second.body
        end

        def test_a_batch_without_jobs_gets_an_empty_reply
          assert_equal "", post(JSON.generate(BatchFixture.batch("jobs" => nil)), auth).body
        end

        def test_the_requests_need_the_token_too
          @store.request_job_action("pedidos", 42, "retry", "ana", now: NOW)

          assert_equal 401, post(batch_json(takes_actions: true), {}).status
          assert_equal 1, @store.open_job_actions("pedidos", now: NOW)
        end

        private

        def post(body, headers = {})
          Rack::MockRequest.new(@app).post(PATH, input: body, **headers)
        end

        # A batch with jobs is bigger than this test's limit, so these go through an app with the default one.
        def reply(body, headers = {})
          app = Ingest.new(store: @store, token: TOKEN, clock: Struct.new(:now).new(NOW))
          Rack::MockRequest.new(app).post(PATH, input: body, **headers)
        end

        def auth(header = "Bearer #{TOKEN}", content_encoding: nil)
          headers = { "HTTP_AUTHORIZATION" => header }
          headers["HTTP_CONTENT_ENCODING"] = content_encoding if content_encoding
          headers
        end

        def valid_json
          JSON.generate(BatchFixture.batch)
        end

        def batch_json(takes_actions:, panel_actions: true)
          jobs = BatchFixture.jobs("takes_actions" => takes_actions, "panel_actions" => panel_actions)
          JSON.generate(BatchFixture.batch("jobs" => jobs))
        end

        def error_of(response)
          JSON.parse(response.body).fetch("error")
        end
      end
    end
  end
end
