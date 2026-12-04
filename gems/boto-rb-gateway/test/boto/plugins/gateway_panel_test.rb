# frozen_string_literal: true

require "test_helper"
require "rack/mock"

module GatewayPanelFakes
  module Gate
  end
end

module Boto
  module Plugins
    # The /_boto path over a real app: the gateway plugin decides whether the management ui answers it.
    class GatewayPanelTest < Minitest::Test
      def teardown = @apps.to_a.each(&:stop)

      def test_panel_is_on_by_default_in_development
        assert_equal 200, request(env_name: "development").get("/_boto").status
      end

      def test_panel_false_leaves_the_path_to_the_gateway
        assert_equal 404, request(env_name: "development", panel: false).get("/_boto").status
      end

      def test_panel_is_off_outside_development
        assert_equal 404, request(env_name: "test").get("/_boto").status
      end

      private

      def request(env_name:, panel: nil)
        plugin = Boto::Plugins::Gateway.new(env_name:, panel:)
        app = Boto::App.new(namespace: GatewayPanelFakes::Gate, plugins: [plugin], env_name:, services: {})
        app.start
        (@apps ||= []) << app
        Rack::MockRequest.new(app)
      end
    end
  end
end
