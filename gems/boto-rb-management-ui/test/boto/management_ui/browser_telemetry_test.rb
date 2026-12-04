# frozen_string_literal: true

require "test_helper"
require "json"
require "boto/telemetry"

module Boto
  module ManagementUi
    class BrowserTelemetryTest < Minitest::Test
      def test_operations_file_is_beside_the_gateway_dir_under_the_frontend_name
        path = BrowserTelemetry.operations_path("/loja/apps/gateway", "painel")

        assert_equal "/loja/apps/painel/public/.boto/operations.json", path
      end

      def test_meta_names_the_rum_path_under_the_frontend_with_the_development_defaults
        meta = JSON.parse(BrowserTelemetry.new(name: "painel").meta)

        assert_equal({ "endpoint" => "/painel/_boto/rum", "sample" => 1.0, "traceSample" => 0.01 }, meta)
      end
    end
  end
end
