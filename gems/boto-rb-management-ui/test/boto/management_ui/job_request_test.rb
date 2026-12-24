# frozen_string_literal: true

require "test_helper"
require "json"
require "rack/mock"
require_relative "monitor/batch_fixture"

module Boto
  module ManagementUi
    # The panel's retry and delete requests, with the attacks a page on another site would try. Each refused request
    # must leave the store as it was.
    class JobRequestTest < Minitest::Test
      NOW = Time.utc(2026, 12, 1, 14, 0, 10)
      HOST = "localhost:3900"
      PATH = "/monitor/services/pedidos/jobs/42/retry"
      USER = "ana"

      def setup
        @store = Monitor::MemoryStore.new(clock: Struct.new(:now).new(NOW))
        seed("pedidos", panel_actions: true)
        @app = build_app(guard: JobRequest::Guard.new(dev_host: "127.0.0.1", restrict_hosts: true))
      end

      def test_a_retry_is_accepted_with_202_and_its_status
        status, headers, body = call

        assert_equal 202, status
        assert_equal({ "action" => "retry", "status" => "pending" }, JSON.parse(body.join))
        assert_equal "no-store", headers["cache-control"]
      end

      def test_the_request_is_stored_with_the_user_of_the_principal
        call

        assert_equal USER, @store.latest_job_actions("pedidos", [42], now: NOW)[42]["user"]
      end

      def test_a_second_request_for_the_same_job_gets_the_open_one
        call
        status, _headers, body = call(path: "/monitor/services/pedidos/jobs/42/delete")

        assert_equal [202, { "action" => "retry", "status" => "pending" }], [status, JSON.parse(body.join)]
        assert_equal 1, @store.open_job_actions("pedidos", now: NOW)
      end

      def test_a_request_without_origin_is_refused
        assert_refused(403, call(headers: { "HTTP_ORIGIN" => nil }))
      end

      def test_a_null_origin_is_refused
        assert_refused(403, call(headers: { "HTTP_ORIGIN" => "null" }))
      end

      def test_an_origin_of_another_host_is_refused
        assert_refused(403, call(headers: { "HTTP_ORIGIN" => "http://evil.test:3900" }))
      end

      def test_the_same_host_on_another_port_is_refused
        assert_refused(403, call(headers: { "HTTP_ORIGIN" => "http://localhost:3901" }))
      end

      def test_a_malformed_origin_is_refused
        ["localhost:3900", "http://localhost:3900/x", "http://user@localhost:3900", "http:// localhost",
         "ftp://localhost:3900"].each do |origin|
          assert_refused(403, call(headers: { "HTTP_ORIGIN" => origin }))
        end
      end

      def test_a_request_without_the_panel_header_is_refused
        assert_refused(403, call(headers: { "HTTP_X_BOTO_PANEL" => nil }))
      end

      def test_the_panel_header_with_another_value_is_refused
        assert_refused(403, call(headers: { "HTTP_X_BOTO_PANEL" => "0" }))
      end

      def test_a_dns_rebinding_host_is_refused_even_with_a_matching_origin
        response = call(headers: { "HTTP_HOST" => "evil.test:3900", "HTTP_ORIGIN" => "http://evil.test:3900" })

        assert_refused(403, response)
        refute_includes response.last.join, "evil.test"
      end

      def test_a_wildcard_listen_address_does_not_allow_another_name
        app = build_app(guard: JobRequest::Guard.new(dev_host: "0.0.0.0", restrict_hosts: true))

        evil = { "HTTP_HOST" => "evil.test:3900", "HTTP_ORIGIN" => "http://evil.test:3900" }
        wildcard = { "HTTP_HOST" => "0.0.0.0:3900", "HTTP_ORIGIN" => "http://0.0.0.0:3900" }

        assert_refused(403, call(app:, headers: evil))
        assert_refused(403, call(app:, headers: wildcard))
      end

      def test_the_listen_host_itself_is_allowed_in_development
        app = build_app(guard: JobRequest::Guard.new(dev_host: "192.168.0.9", restrict_hosts: true))

        assert_equal 202, call(app:, headers: { "HTTP_HOST" => "192.168.0.9:3900",
                                                "HTTP_ORIGIN" => "http://192.168.0.9:3900" }).first
      end

      def test_an_ipv6_loopback_with_a_port_is_allowed
        response = call(headers: { "HTTP_HOST" => "[::1]:3900", "HTTP_ORIGIN" => "http://[::1]:3900" })

        assert_equal 202, response.first
      end

      def test_a_job_id_that_is_not_a_positive_bigint_is_not_found
        ["0", "-1", "abc", "1.5", "9999999999999999999", "9223372036854775808", "0042"].each do |job_id|
          assert_equal 404, call(path: "/monitor/services/pedidos/jobs/#{job_id}/retry").first, job_id
        end
        assert_equal 202, call(path: "/monitor/services/pedidos/jobs/9223372036854775807/retry").first
      end

      def test_an_unknown_action_is_not_found
        assert_equal 404, call(path: "/monitor/services/pedidos/jobs/42/hack").first
      end

      def test_get_and_head_are_not_allowed_with_allow_post
        %w[GET HEAD].each do |method|
          status, headers, = call(method:)

          assert_equal [405, "POST"], [status, headers["allow"]]
        end
      end

      def test_a_service_without_jobs_is_not_found
        assert_equal 404, call(path: "/monitor/services/vazio/jobs/42/retry").first
      end

      def test_a_service_with_panel_actions_off_is_forbidden_and_stores_nothing
        seed("fechado", panel_actions: false)

        assert_equal 403, call(path: "/monitor/services/fechado/jobs/42/retry").first
        assert_equal 0, @store.open_job_actions("fechado", now: NOW)
      end

      def test_more_than_one_hundred_open_requests_are_throttled
        Monitor::JobActions::MAX_OPEN.times do |index|
          @store.request_job_action("pedidos", index + 1, "retry", USER, now: NOW)
        end

        assert_equal 429, call(path: "/monitor/services/pedidos/jobs/500/retry").first
        assert_equal Monitor::JobActions::MAX_OPEN, @store.open_job_actions("pedidos", now: NOW)
      end

      def test_a_refused_request_never_touches_the_store
        app = build_app(store: -> { raise "store touched" }, guard: JobRequest::Guard.new)

        assert_refused(403, call(app:, headers: { "HTTP_ORIGIN" => nil }))
      end

      def test_a_path_outside_the_route_is_left_to_the_other_apps
        assert_nil call(path: "/monitor/services.json")
      end

      def test_a_refusal_echoes_no_value_of_the_request
        response = call(headers: { "HTTP_ORIGIN" => "http://evil.test:3900", "HTTP_HOST" => "evil.test:3900" })

        assert_equal({ "error" => JobRequest::Guard::MESSAGES[:host] }, JSON.parse(response.last.join))
        refute_includes response.last.join, "evil.test"
      end

      private

      def seed(service, panel_actions:)
        jobs = Monitor::BatchFixture.jobs("panel_actions" => panel_actions)
        batch = Monitor::BatchFixture.batch("service" => service, "jobs" => jobs)
        @store.ingest(Monitor::BatchSchema.validate(batch), received_at: NOW)
      end

      def build_app(guard:, store: -> { @store })
        JobRequest.new(store: store, guard: guard, clock: Struct.new(:now).new(NOW))
      end

      # Runs the request with a valid panel call unless a header or the path is changed.
      def call(path: PATH, method: "POST", headers: {}, app: @app)
        env = Rack::MockRequest.env_for(path, { "REQUEST_METHOD" => method, "HTTP_HOST" => HOST,
                                                "HTTP_ORIGIN" => "http://#{HOST}", "HTTP_X_BOTO_PANEL" => "1" }
                                                .merge(headers))
        app.call(env, user: USER)
      end

      # A refused request answers with the status and leaves no request in the store.
      def assert_refused(status, response)
        assert_equal status, response.first
        assert_equal 0, @store.open_job_actions("pedidos", now: NOW)
      end
    end
  end
end
