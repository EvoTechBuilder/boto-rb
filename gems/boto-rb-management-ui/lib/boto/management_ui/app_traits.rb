# frozen_string_literal: true

module Boto
  module ManagementUi
    # What a running app declares, read from its plugins and endpoints. Plugins are found by plugin_name, so the
    # panel never needs the gem that defines them.
    module AppTraits
      TELEMETRY = :telemetry
      DATABASE = :database
      GATEWAY = :gateway
      JOBS = :jobs
      BROWSER_BASE = "/"

      module_function

      def plugin(app, name)
        app.plugins.find { |plugin| plugin.class.plugin_name == name }
      end

      def telemetry?(app) = !plugin(app, TELEMETRY).nil?

      def database?(app) = !plugin(app, DATABASE).nil?

      def gateway_plugin(app) = plugin(app, GATEWAY)

      # SSE and WebSocket endpoints both report to the stream observer, so both get the Streams section.
      def streams?(app) = app.endpoints.any? { |endpoint| endpoint.events? || endpoint.socket? }

      # The jobs plugin reports to the telemetry; without telemetry there is no batch to show them.
      def jobs?(app) = !plugin(app, JOBS).nil? && telemetry?(app)

      # A spa is an app whose telemetry takes the browser's beacons (telemetry browser: on); the meta is nil when off.
      def spa?(app)
        telemetry = plugin(app, TELEMETRY)
        telemetry.respond_to?(:browser_meta) && !telemetry.browser_meta(base: BROWSER_BASE).nil?
      end
    end
  end
end
