# frozen_string_literal: true

require "test_helper"
require "json"
require "rack/mock"
require "boto/telemetry"
require "boto/telemetry/delivery/in_process"
require_relative "../../support/panel_fakes"

module Boto
  module ManagementUi
    # The browser side of a spa: a beacon goes through the real :telemetry agent and reaches the store in process.
    class SpasTest < Minitest::Test
      SPA = "painel"
      RUM_PATH = "/spas/#{SPA}/rum"
      RUM_BODY = JSON.generate(v: 1, route: "/pedidos/:id", browser: "Mozilla/5.0 Chrome/131.0.0.0",
                               events: [{ t: "view" }, { t: "vital", name: "LCP", value: 1820 }])

      def setup
        @store = Monitor::MemoryStore.new(clock: Struct.new(:now).new(Time.now.utc))
        @receiver = InProcessReceiver.new(store: @store)
        @spas = Spas.new(apps: { SPA => spa(browser: true) })
        @spas.start
        Boto::Telemetry::Delivery::InProcess.register(@receiver)
      end

      def teardown
        @spas.stop
        Boto::Telemetry::Delivery::InProcess.unregister(@receiver)
        PanelFakes.stop_started
      end

      def test_a_beacon_batch_of_the_real_agent_reaches_the_store
        assert_equal 204, post(RUM_PATH, RUM_BODY).status

        @spas.flush

        assert_equal [SPA], @store.services
      end

      def test_the_config_names_the_rum_path_of_this_origin
        response = get("/spas/#{SPA}/telemetry.json")

        assert_equal 200, response.status
        assert_equal({ "endpoint" => RUM_PATH }, JSON.parse(response.body))
      end

      def test_the_config_takes_only_get_and_head
        assert_equal 405, post("/spas/#{SPA}/telemetry.json", "").status
      end

      def test_a_spa_without_browser_has_no_routes
        spas = Spas.new(apps: { SPA => spa(browser: false) })

        assert_equal 404, Rack::MockRequest.new(spas).get("/spas/#{SPA}/telemetry.json").status
        assert_nil spas.call(Rack::MockRequest.env_for("/services.json"))
      end

      def test_a_frontend_on_vite_gets_its_config_and_beacon_route
        spas = Spas.new(apps: { "storefront" => PanelFakes.frontend(browser: true) })
        mock = Rack::MockRequest.new(spas)

        config = mock.get("/spas/storefront/telemetry.json")
        beacon = mock.post("/spas/storefront/rum", input: RUM_BODY, "CONTENT_TYPE" => "text/plain",
                                                   "HTTP_SEC_FETCH_SITE" => "same-origin")

        assert_equal({ "endpoint" => "/spas/storefront/rum" }, JSON.parse(config.body))
        assert_equal 204, beacon.status
      end

      def test_a_path_outside_spas_falls_through
        assert_nil @spas.call(Rack::MockRequest.env_for("/services.json"))
      end

      def test_the_beacon_of_an_unknown_spa_is_not_found
        assert_equal 404, post("/spas/outro/rum", RUM_BODY).status
      end

      private

      def spa(browser:)
        PanelFakes.run_app(PanelFakes::Borda, port: 4102, plugins: [PanelFakes.telemetry(browser: browser)])
      end

      def get(path) = Rack::MockRequest.new(@spas).get(path)

      def post(path, body)
        Rack::MockRequest.new(@spas).post(path, input: body, "CONTENT_TYPE" => "text/plain",
                                                "HTTP_SEC_FETCH_SITE" => "same-origin")
      end
    end
  end
end
