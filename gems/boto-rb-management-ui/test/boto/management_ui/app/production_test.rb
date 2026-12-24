# frozen_string_literal: true

require "test_helper"
require "json"
require "rack/mock"
require "boto/security"
require_relative "../monitor/batch_fixture"
require_relative "../../../support/panel_fakes"

module Boto
  module ManagementUi
    # Production: the panel sits behind Basic auth, and only the ingest takes the monitor token instead.
    class AppProductionTest < Minitest::Test
      TOKEN = "monitor-token"
      USER = "ana"
      PASSWORD = "s3cret"
      PASSWORD_HASH = Boto::Security::Password.hash(PASSWORD)
      PRODUCTION_ENV = {
        "BOTO_MONITOR_TOKEN" => TOKEN, "DATABASE_URL" => "sqlite://unused.sqlite3",
        "BOTO_MANAGEMENT_USERS" => "#{USER}:#{PASSWORD_HASH}"
      }.freeze

      # Production with the store handed in: the database is opened only by Setup#store, tested in setup_test.
      class MemoryProductionSetup < Setup
        def initialize(store:, env: PRODUCTION_ENV)
          super(env_name: "production", env: env)
          @store = store
        end

        attr_reader :store
      end

      JOB_PATH = "/monitor/services/pedidos/jobs/42/retry"
      PANEL_HEADERS = { "HTTP_X_BOTO_PANEL" => "1", "HTTP_HOST" => "painel.loja.test",
                        "HTTP_ORIGIN" => "http://painel.loja.test" }.freeze

      def setup
        @store = Monitor::MemoryStore.new(clock: Struct.new(:now).new(Time.now.utc))
      end

      def test_the_panel_asks_for_basic_auth
        response = mock.get("/")

        assert_equal 401, response.status
        assert_equal %(Basic realm="Boto"), response.headers["www-authenticate"]
      end

      def test_the_monitor_json_asks_for_basic_auth
        assert_equal 401, mock.get("/monitor/services.json").status
      end

      def test_the_spa_beacon_and_its_config_ask_for_basic_auth
        assert_equal 401, mock.get("/spas/painel/telemetry.json").status
        assert_equal 401, mock.post("/spas/painel/rum", input: "{}").status
      end

      def test_wrong_password_is_unauthorized
        assert_equal 401, mock.get("/", "HTTP_AUTHORIZATION" => basic("ana", "errada")).status
      end

      def test_unknown_user_is_unauthorized
        assert_equal 401, mock.get("/", "HTTP_AUTHORIZATION" => basic("bia", PASSWORD)).status
      end

      def test_the_right_credentials_open_the_panel
        response = mock.get("/", "HTTP_AUTHORIZATION" => basic(USER, PASSWORD))

        assert_equal 200, response.status
      end

      def test_the_ingest_does_not_ask_for_basic_auth_but_takes_the_token
        response = mock.post("/ingest", input: JSON.generate(Monitor::BatchFixture.batch),
                                        "HTTP_AUTHORIZATION" => "Bearer #{TOKEN}")

        assert_equal 202, response.status
        assert_equal ["pedidos"], @store.services
      end

      def test_the_ingest_refuses_a_wrong_token
        response = mock.post("/ingest", input: JSON.generate(Monitor::BatchFixture.batch),
                                        "HTTP_AUTHORIZATION" => "Bearer errado")

        assert_equal 401, response.status
        assert_empty @store.services
      end

      def test_the_ingest_refuses_a_batch_through_a_public_proxy
        response = mock.post("/ingest", input: JSON.generate(Monitor::BatchFixture.batch),
                                        "HTTP_AUTHORIZATION" => "Bearer #{TOKEN}",
                                        "HTTP_X_FORWARDED_FOR" => "203.0.113.7")

        assert_equal 403, response.status
        assert_empty @store.services
      end

      def test_public_ingest_lets_the_batch_through_the_public_proxy
        env = PRODUCTION_ENV.merge("BOTO_MONITOR_PUBLIC_INGEST" => "1")
        app = build_app(env: env)
        response = Rack::MockRequest.new(app).post("/ingest", input: JSON.generate(Monitor::BatchFixture.batch),
                                                              "HTTP_AUTHORIZATION" => "Bearer #{TOKEN}",
                                                              "HTTP_X_FORWARDED_FOR" => "203.0.113.7")

        assert_equal 202, response.status
      end

      def test_a_client_with_too_many_wrong_passwords_is_refused_before_the_password_check
        with_frozen_throttle_clock do
          app = build_app
          Boto::Security::LoginThrottle::LIMIT.times { assert_equal 401, get(app, basic(USER, "errada")).status }

          response = get(app, basic(USER, PASSWORD))
          assert_equal 429, response.status
          assert_operator response.headers["retry-after"].to_i, :positive?
          assert_equal 200, get(app, basic(USER, PASSWORD), addr: "203.0.113.8").status
        end
      end

      def test_requests_without_credentials_do_not_count_as_failures
        app = build_app
        (Boto::Security::LoginThrottle::LIMIT + 1).times { assert_equal 401, get(app, nil).status }

        assert_equal 200, get(app, basic(USER, PASSWORD)).status
      end

      def test_a_job_request_without_login_is_unauthorized_and_stores_nothing
        seed_jobs
        response = mock.post(JOB_PATH, PANEL_HEADERS)

        assert_equal 401, response.status
        assert_equal 0, @store.open_job_actions("pedidos", now: Time.now.utc)
      end

      def test_a_job_request_with_a_wrong_password_is_unauthorized_and_stores_nothing
        seed_jobs
        response = mock.post(JOB_PATH, PANEL_HEADERS.merge("HTTP_AUTHORIZATION" => basic(USER, "errada")))

        assert_equal 401, response.status
        assert_equal 0, @store.open_job_actions("pedidos", now: Time.now.utc)
      end

      def test_a_job_request_with_login_is_stored_with_the_user_of_the_login
        seed_jobs
        response = mock.post(JOB_PATH, PANEL_HEADERS.merge("HTTP_AUTHORIZATION" => basic(USER, PASSWORD)))

        assert_equal 202, response.status
        assert_equal USER, @store.latest_job_actions("pedidos", [42], now: Time.now.utc)[42]["user"]
      end

      private

      def seed_jobs
        batch = Monitor::BatchFixture.batch("jobs" => Monitor::BatchFixture.jobs)
        @store.ingest(Monitor::BatchSchema.validate(batch), received_at: Time.now.utc)
      end

      def get(app, authorization, addr: "203.0.113.7")
        headers = { "REMOTE_ADDR" => addr }
        headers["HTTP_AUTHORIZATION"] = authorization if authorization
        Rack::MockRequest.new(app).get("/", headers)
      end

      # The scrypt checks are slow enough to cross the end of the minute, which resets the failures.
      def with_frozen_throttle_clock
        clock = Boto::Security::LoginThrottle::MONOTONIC
        now = clock.call
        clock.define_singleton_method(:call) { now }
        yield
      ensure
        clock.singleton_class.remove_method(:call)
      end

      def mock = Rack::MockRequest.new(build_app)

      def build_app(env: PRODUCTION_ENV)
        App.new(context, setup: MemoryProductionSetup.new(store: @store, env: env))
      end

      def context
        PanelFakes.context(apps: {}, ports: {})
      end

      def basic(user, password) = "Basic #{["#{user}:#{password}"].pack('m0')}"
    end
  end
end
