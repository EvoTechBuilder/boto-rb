# frozen_string_literal: true

module Boto
  module ManagementUi
    # What a running app declares, read from its plugins and endpoints. Plugins are found by plugin_name, so the
    # panel never needs the gem that defines them.
    module AppTraits
      TELEMETRY = :telemetry
      DATABASE = :database
      GATEWAY = :gateway
      BROWSER_BASE = "/"

      module_function

      def plugin(app, name)
        app.plugins.find { |plugin| plugin.class.plugin_name == name }
      end

      def telemetry?(app) = !plugin(app, TELEMETRY).nil?

      def database?(app) = !plugin(app, DATABASE).nil?

      def gateway_plugin(app) = plugin(app, GATEWAY)

      def streams?(app) = app.endpoints.any?(&:events?)

      # A spa is an app whose telemetry takes the browser's beacons (telemetry browser: on); the meta is nil when off.
      def spa?(app)
        telemetry = plugin(app, TELEMETRY)
        telemetry.respond_to?(:browser_meta) && !telemetry.browser_meta(base: BROWSER_BASE).nil?
      end
    end
  end
end
