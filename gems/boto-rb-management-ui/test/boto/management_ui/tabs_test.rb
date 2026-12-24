# frozen_string_literal: true

require "test_helper"
require_relative "../../support/panel_fakes"

module Boto
  module ManagementUi
    class TabsTest < Minitest::Test
      def teardown = PanelFakes.stop_started

      def test_without_a_gateway_there_is_no_gateway_tab
        refute_includes Tabs.main(context(gateway: nil, telemetry: true)), "gateway"
      end

      def test_with_a_gateway_the_gateway_tab_comes_after_the_services
        assert_equal %w[services gateway monitor], Tabs.main(context(gateway: "gateway", telemetry: true))
      end

      def test_with_telemetry_the_monitor_opens_first
        assert_equal "monitor", Tabs.default_main(Tabs.main(context(gateway: nil, telemetry: true)))
      end

      def test_without_telemetry_there_is_no_monitor_tab_and_the_services_open
        tabs = Tabs.main(context(gateway: nil, telemetry: false))

        assert_equal %w[services], tabs
        assert_equal "services", Tabs.default_main(tabs)
      end

      def test_telemetry_gives_the_four_service_subtabs
        assert_equal %w[routes errors traces runtime], Tabs.service(run_app(telemetry: true))
      end

      def test_a_frontend_with_telemetry_opens_the_monitor
        frontends = { "storefront" => PanelFakes.frontend(browser: true) }

        assert_equal %w[services monitor], Tabs.main(PanelFakes.context(apps: {}, frontends: frontends))
      end

      def test_a_frontend_without_telemetry_has_no_monitor
        frontends = { "storefront" => PanelFakes::FrontendConfiguration.new(plugins: [], env: nil) }

        assert_equal %w[services], Tabs.main(PanelFakes.context(apps: {}, frontends: frontends))
      end

      def test_n_plus_one_comes_only_with_telemetry_and_the_database
        assert_equal %w[routes errors traces runtime n_plus_one], Tabs.service(run_app(telemetry: true, database: true))
        assert_equal [], Tabs.service(run_app(database: true))
        assert_equal [], Tabs.service(run_app(telemetry: false))
      end

      def test_streams_come_with_an_endpoint_that_declares_events
        assert_includes Tabs.service(run_app(telemetry: true, namespace: PanelFakes::Streams)), "streams"
      end

      def test_streams_come_with_an_endpoint_that_declares_a_socket
        assert_includes Tabs.service(run_app(telemetry: true, namespace: PanelFakes::Sockets)), "streams"
      end

      def test_streams_stay_out_without_events_or_sockets
        refute_includes Tabs.service(run_app(telemetry: true)), "streams"
      end

      def test_jobs_come_last_with_the_jobs_plugin_and_telemetry
        assert_equal %w[routes errors traces runtime jobs], Tabs.service(run_app(telemetry: true, jobs: true))
      end

      def test_jobs_need_telemetry_too_and_no_plugin_is_no_tab
        refute_includes Tabs.service(run_app(jobs: true)), "jobs"
        refute_includes Tabs.service(run_app(telemetry: true)), "jobs"
      end

      def test_a_spa_with_browser_telemetry_gets_its_own_subtabs
        spa = run_app(telemetry: true, browser: true)

        assert_equal %w[pages js_errors apis traces runtime], Tabs.service(spa)
      end

      private

      def context(gateway:, telemetry:)
        apps = { "pedidos" => run_app(telemetry: telemetry) }
        gateways = gateway ? { gateway => [] } : {}
        PanelFakes.context(apps: apps, gateways: gateways)
      end

      def run_app(telemetry: false, database: false, browser: false, jobs: false, namespace: PanelFakes::Pedidos)
        plugins = []
        plugins << PanelFakes.telemetry(browser: browser) if telemetry || browser
        plugins << PanelFakes.database if database
        plugins << PanelFakes.jobs if jobs
        PanelFakes.run_app(namespace, port: 4102, plugins: plugins)
      end
    end
  end
end
