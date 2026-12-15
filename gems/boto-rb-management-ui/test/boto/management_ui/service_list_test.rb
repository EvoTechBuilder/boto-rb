# frozen_string_literal: true

require "test_helper"
require_relative "../../support/panel_fakes"

module Boto
  module ManagementUi
    class ServiceListTest < Minitest::Test
      def teardown = PanelFakes.stop_started

      def test_without_a_gateway_lists_every_app_with_its_own_port
        list = ServiceList.new(run_context).entries

        assert_equal %w[catalogo pedidos painel], list.map(&:name)
        assert_equal [nil, nil, nil], list.map(&:via)
        assert_equal "http://127.0.0.1:4102#{Boto::App::OPENAPI_PATH}", list[1].openapi
      end

      def test_with_a_gateway_lists_the_apps_it_does_not_mount_too
        list = ServiceList.new(run_context(with_gateway: true)).entries

        assert_equal %w[gateway catalogo pedidos painel], list.map(&:name)
        assert_nil list.find { |service| service.name == "pedidos" }.via
      end

      def test_a_mounted_service_gets_its_address_and_links_through_the_gateway
        catalogo = ServiceList.new(run_context(with_gateway: true)).entries.find { |s| s.name == "catalogo" }

        assert_equal "/contas", catalogo.prefix
        assert_equal "http://127.0.0.1:3000/contas", catalogo.via
        assert_equal "http://127.0.0.1:3000/contas#{Boto::App::OPENAPI_PATH}", catalogo.openapi
      end

      def test_types_are_gateway_spa_and_service
        types = ServiceList.new(run_context(with_gateway: true)).entries.to_h { |service| [service.name, service.type] }

        assert_equal({ "gateway" => "gateway", "catalogo" => "service", "pedidos" => "service", "painel" => "spa" },
                     types)
      end

      def test_a_spa_served_by_vite_is_listed_with_its_port_and_health
        context = run_context.with(frontends: { "board" => PanelFakes.frontend(browser: true) },
                                   ports: run_context.ports.merge("board" => 5173))
        board = ServiceList.new(context, frontend_check: answering(5173)).entries.last

        assert_equal ["board", "spa", 5173, HealthProbe::READY],
                     [board.name, board.type, board.port, board.health.status]
        assert_equal Tabs::SPA_SUBTABS, board.tabs
        assert_nil board.openapi
        assert_empty board.routes
      end

      def test_a_spa_without_config_plugins_is_listed_without_env_nor_subtabs
        context = run_context.with(ports: run_context.ports.merge("board" => 5173))
        board = ServiceList.new(context, frontend_check: answering(5173)).entries.last

        assert_equal %w[board spa], [board.name, board.type]
        assert_nil board.random_port
        assert_empty board.env
        assert_empty board.tabs
      end

      def test_a_spa_behind_the_gateway_gets_its_address
        board_mount = ["board", "/board", PanelFakes.frontend]
        catalogo = PanelFakes.catalogo_app(port: 4101)
        gateway = PanelFakes.run_app(PanelFakes::Gateway, port: 3000,
                                                          plugins: [PanelFakes.gateway_plugin([board_mount])])
        context = PanelFakes.context(apps: { "gateway" => gateway, "catalogo" => catalogo },
                                     ports: { "gateway" => 3000, "catalogo" => 4101, "board" => 5173 },
                                     gateways: { "gateway" => ["board"] })
        board = ServiceList.new(context, frontend_check: answering(5173)).entries.last

        assert_equal ["/board", "http://127.0.0.1:3000/board"], [board.prefix, board.via]
      end

      private

      # The Vite of the port answers; any other port is a test error.
      def answering(port)
        ->(asked) { asked == port ? HealthProbe::Result.new(status: HealthProbe::READY, detail: nil) : flunk }
      end

      # catalogo is mounted by the gateway under /contas; pedidos is not a ref of it; painel is a spa.
      def run_context(with_gateway: false)
        catalogo = PanelFakes.catalogo_app(port: 4101)
        apps = { "catalogo" => catalogo, "pedidos" => pedidos_app, "painel" => painel_app }
        ports = { "catalogo" => 4101, "pedidos" => 4102, "painel" => 4103 }
        gateways = {}
        if with_gateway
          apps = { "gateway" => gateway_app(catalogo) }.merge(apps)
          ports = { "gateway" => 3000 }.merge(ports)
          gateways = { "gateway" => ["catalogo"] }
        end
        PanelFakes.context(apps: apps, ports: ports, gateways: gateways)
      end

      def pedidos_app
        PanelFakes.run_app(PanelFakes::Pedidos, port: 4102, plugins: [PanelFakes.telemetry, PanelFakes.database])
      end

      def painel_app
        PanelFakes.run_app(PanelFakes::Borda, port: 4103, plugins: [PanelFakes.telemetry(browser: true)])
      end

      def gateway_app(catalogo)
        PanelFakes.run_app(PanelFakes::Gateway, port: 3000,
                                                plugins: [PanelFakes.gateway_plugin([["catalogo", "/contas", catalogo]])])
      end
    end
  end
end
