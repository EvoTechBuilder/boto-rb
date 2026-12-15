# frozen_string_literal: true

require "test_helper"
require_relative "../../support/panel_fakes"

module Boto
  module ManagementUi
    class GatewayViewTest < Minitest::Test
      def setup
        failing = PanelFakes.health(checks: { "database" => -> { false } })
        @catalogo = PanelFakes.catalogo_app(port: 4101)
        @pedidos = PanelFakes.run_app(PanelFakes::Pedidos, port: 4102, plugins: [failing])
        @probed_ports = []
      end

      def teardown = PanelFakes.stop_started

      def test_each_entry_has_the_prefix_the_mount_gave_and_the_target_port_and_address
        entry = entry_for("catalogo")

        assert_equal ["/contas", :service, 4101, "http://127.0.0.1:3000/contas"],
                     [entry.prefix, entry.kind, entry.port, entry.address]
        assert_equal :ready, entry.health.status
      end

      def test_a_frontend_is_a_spa_and_is_unknown_while_its_vite_does_not_answer
        entry = entry_for("painel")

        assert_equal [:spa, :unknown, 4103], [entry.kind, entry.health.status, entry.port]
        assert_equal [4103], @probed_ports
      end

      def test_a_failing_destination_shows_failing
        assert_equal :failing, entry_for("pedidos").health.status
      end

      def test_without_a_gateway_there_is_no_view
        context = PanelFakes.context(apps: { "catalogo" => @catalogo }, ports: { "catalogo" => 4101 })

        assert_nil GatewayView.new(context).entries
      end

      # Port 1 has no listener on loopback, so the probe answers without touching the network.
      def test_a_frontend_that_does_not_answer_is_unknown
        assert_equal :unknown, HealthProbe.frontend(1).status
      end

      private

      def entry_for(target) = entries.find { |entry| entry.target == target }

      def entries
        @entries ||= GatewayView.new(context, frontend_check: method(:frontend_check)).entries
      end

      def frontend_check(port)
        @probed_ports << port
        HealthProbe::Result.new(status: HealthProbe::UNKNOWN, detail: nil)
      end

      # catalogo ready under /contas, pedidos failing under /pedidos, painel a frontend under /painel.
      def context
        mounts = [["catalogo", "/contas", @catalogo], ["pedidos", "/pedidos", @pedidos],
                  ["painel", "/painel", PanelFakes::Frontend.new]]
        gateway = PanelFakes.run_app(PanelFakes::Gateway, port: 3000,
                                                          plugins: [PanelFakes.gateway_plugin(mounts)])
        PanelFakes.context(apps: { "gateway" => gateway, "catalogo" => @catalogo, "pedidos" => @pedidos },
                           ports: { "gateway" => 3000, "catalogo" => 4101, "pedidos" => 4102, "painel" => 4103 },
                           gateways: { "gateway" => %w[catalogo pedidos painel] })
      end
    end
  end
end
