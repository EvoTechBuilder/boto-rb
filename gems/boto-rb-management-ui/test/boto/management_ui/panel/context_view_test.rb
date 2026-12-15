# frozen_string_literal: true

require "test_helper"
require "json"
require "rack/mock"
require_relative "../../../support/panel_fakes"

module Boto
  module ManagementUi
    class ContextViewTest < Minitest::Test
      def teardown = PanelFakes.stop_started

      def test_html_has_the_gateway_tab_and_its_table_when_the_run_has_a_gateway
        html = get("/_boto", with_gateway: true).body

        assert_includes html, "data-main=\"gateway\""
        assert_includes html, "<table class=\"gateway-table\">"
        assert_includes html, "<code class=\"prefix\">/contas</code>"
        assert_includes html, "http://127.0.0.1:3000/contas"
        assert_includes html, "<span class=\"badge badge--gateway\">gateway</span>"
        assert_includes html, "via gateway"
      end

      def test_html_has_no_gateway_tab_without_a_gateway
        html = get("/_boto", with_gateway: false).body

        refute_includes html, "data-main=\"gateway\""
        refute_includes html, "gateway-table"
        assert_includes html, "data-main=\"services\""
      end

      def test_html_has_no_monitor_tab_without_telemetry
        html = get("/_boto", with_gateway: false, telemetry: false).body

        refute_includes html, "data-main=\"monitor\""
        assert_includes html, "<h2 class=\"service__name\">catalogo</h2>"
      end

      def test_services_json_lists_the_subtabs_of_each_service
        services = JSON.parse(get("/_boto/services.json", with_gateway: true).body)["services"]
        tabs = services.to_h { |service| [service["name"], service["tabs"]] }

        assert_equal %w[routes errors traces runtime n_plus_one], tabs["pedidos"]
        assert_equal [], tabs["catalogo"]
      end

      def test_the_monitor_script_gets_the_subtabs_in_the_monitor_section
        html = get("/_boto", with_gateway: true).body

        assert_includes html, "&quot;pedidos&quot;:[&quot;routes&quot;,&quot;errors&quot;"
      end

      private

      def get(path, with_gateway: false, telemetry: true)
        Rack::MockRequest.new(panel(with_gateway: with_gateway, telemetry: telemetry)).get(path)
      end

      def panel(with_gateway:, telemetry:)
        catalogo = PanelFakes.catalogo_app(port: 4101)
        pedidos = PanelFakes.run_app(PanelFakes::Pedidos, port: 4102, plugins: pedidos_plugins(telemetry))
        apps = { "catalogo" => catalogo, "pedidos" => pedidos }
        ports = { "catalogo" => 4101, "pedidos" => 4102 }
        gateways = {}
        if with_gateway
          apps = { "gateway" => gateway(catalogo) }.merge(apps)
          ports = { "gateway" => 3000 }.merge(ports)
          gateways = { "gateway" => ["catalogo"] }
        end
        context = PanelFakes.context(apps: apps, ports: ports, gateways: gateways)
        Boto::ManagementUi::Panel.new(context: context, env_name: "development", monitor_api: -> {},
                                      base: "/_boto")
      end

      def pedidos_plugins(telemetry)
        plugins = [PanelFakes.database]
        plugins.unshift(PanelFakes.telemetry) if telemetry
        plugins
      end

      def gateway(catalogo)
        PanelFakes.run_app(PanelFakes::Gateway, port: 3000,
                                                plugins: [PanelFakes.gateway_plugin([["catalogo", "/contas", catalogo]])])
      end
    end
  end
end
