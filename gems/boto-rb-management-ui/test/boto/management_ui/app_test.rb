# frozen_string_literal: true

require "test_helper"
require "json"
require "rack/mock"
require "boto/telemetry"
require "boto/telemetry/delivery/in_process"
require_relative "monitor/batch_fixture"
require_relative "../../support/panel_fakes"

module Boto
  module ManagementUi
    # The app in development: the panel at the root, the ingest, and the browser side of the spa of the run.
    class AppTest < Minitest::Test
      SPA = "painel"
      RUM_BODY = JSON.generate(v: 1, route: "/pedidos/:id", browser: "Mozilla/5.0 Chrome/131.0.0.0",
                               events: [{ t: "view" }, { t: "vital", name: "LCP", value: 1820 }])

      # A setup with the store handed in, so a test reads what the app stored.
      class MemorySetup < Setup
        def initialize(store:)
          super(env_name: "development", env: {})
          @store = store
        end

        attr_reader :store
      end

      def setup
        @store = Monitor::MemoryStore.new(clock: Struct.new(:now).new(Time.now.utc))
        @app = nil
      end

      def teardown
        @app&.stop
        PanelFakes.stop_started
      end

      def test_panel_is_served_at_the_root
        response = mock.get("/")

        assert_equal 200, response.status
        assert_equal "text/html; charset=utf-8", response.headers["content-type"]
        assert_includes response.body, 'href="/panel.css"'
        assert_includes response.body, 'src="/monitor.js"'
      end

      def test_json_stylesheet_and_script_are_at_the_root
        services = JSON.parse(mock.get("/services.json").body)["services"].map { it["name"] }

        assert_includes services, "catalogo"
        assert_equal "text/css; charset=utf-8", mock.get("/panel.css").headers["content-type"]
        assert_equal 200, mock.get("/monitor.js").status
      end

      def test_monitor_json_is_under_the_monitor_path
        response = mock.get("/monitor/services.json")

        assert_equal 200, response.status
        assert_equal "application/json", response.headers["content-type"].split(";").first
      end

      def test_unknown_path_is_not_found
        assert_equal 404, mock.get("/nao-existe").status
      end

      def test_ingest_takes_a_batch_without_a_token_in_development
        response = mock.post("/ingest", input: JSON.generate(Monitor::BatchFixture.batch))

        assert_equal 202, response.status
        assert_equal ["pedidos"], @store.services
      end

      def test_telemetry_config_of_a_spa_with_browser_points_to_its_rum_path
        response = mock.get("/spas/#{SPA}/telemetry.json")

        assert_equal 200, response.status
        assert_equal({ "endpoint" => "/spas/#{SPA}/rum" }, JSON.parse(response.body))
        assert_equal "no-store", response.headers["cache-control"]
      end

      def test_telemetry_config_is_not_found_for_a_spa_without_browser
        app_with(browser: false)

        assert_equal 404, mock.get("/spas/#{SPA}/telemetry.json").status
      end

      def test_telemetry_config_is_not_found_for_an_unknown_spa
        assert_equal 404, mock.get("/spas/outro/telemetry.json").status
      end

      def test_rum_of_an_unknown_spa_is_not_found
        assert_equal 404, mock.post("/spas/outro/rum", input: RUM_BODY).status
      end

      def test_rum_refuses_a_cross_origin_beacon
        response = mock.post("/spas/#{SPA}/rum", input: RUM_BODY, "CONTENT_TYPE" => "text/plain")

        assert_equal 403, response.status
      end

      def test_a_job_request_in_development_is_stored_for_the_development_user
        batch = Monitor::BatchFixture.batch("jobs" => Monitor::BatchFixture.jobs)
        @store.ingest(Monitor::BatchSchema.validate(batch), received_at: Time.now.utc)
        headers = { "HTTP_X_BOTO_PANEL" => "1", "HTTP_HOST" => "127.0.0.1:3900", "HTTP_ORIGIN" => "http://127.0.0.1:3900" }
        response = mock.post("/monitor/services/pedidos/jobs/42/retry", headers)

        assert_equal 202, response.status
        assert_equal "development", @store.latest_job_actions("pedidos", [42], now: Time.now.utc)[42]["user"]
      end

      def test_start_registers_the_in_process_receiver_until_stop
        app_with(browser: false)
        @app.start

        refute_nil Boto::Telemetry::Delivery::InProcess.receiver

        @app.stop
        assert_nil Boto::Telemetry::Delivery::InProcess.receiver
      end

      private

      def mock = Rack::MockRequest.new(app)

      def app
        @app ||= build_app(context_with(browser: true))
      end

      def app_with(browser:)
        @app = build_app(context_with(browser: browser))
      end

      def build_app(context)
        App.new(context, setup: MemorySetup.new(store: @store))
      end

      def context_with(browser:)
        apps = {
          "catalogo" => PanelFakes.run_app(PanelFakes::Catalogo, port: 4101),
          SPA => PanelFakes.run_app(PanelFakes::Borda, port: 4102, plugins: [PanelFakes.telemetry(browser: browser)])
        }
        PanelFakes.context(apps: apps, ports: { "catalogo" => 4101, SPA => 4102 })
      end
    end
  end
end
