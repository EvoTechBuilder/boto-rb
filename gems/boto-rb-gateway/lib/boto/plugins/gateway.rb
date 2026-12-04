# frozen_string_literal: true

require "monitor"
require "rack/urlmap"

module Boto
  module Plugins
    # Mounts the referenced HTTP services under their prefixes in this process, so one port serves the solution.
    # Runs before routing: a path no prefix claims falls through to the gateway's own endpoints.
    # It also runs the monitor: POST /_boto/ingest receives the agents' batches. In production it does not route
    # the services (the ingress does that), it only receives and shows; the panel then sits behind the :auth.
    class Gateway < Boto::Plugin
      scope :global

      CASCADE_HEADER = "x-cascade"
      CASCADE_PASS = "pass"
      BOOLEANS = [true, false].freeze
      PANEL_ENVS = %w[development production].freeze
      INGEST_PATH = "/_boto/ingest"
      OPEN = ->(env, app) { app.call(env) }

      # monitor_store is opened on first use: global plugins start before endpoint ones, so the :database
      # connection is not open yet at start. retention exists only in production, once the store is open.
      attr_reader :app, :mounts, :retention, :browsers

      def attach(app)
        @app = app
        @namespace = Object.const_get(app.title)
        @setup.check!(app.plugins.map { |plugin| plugin.class.plugin_name })
        @auth = app.plugins.find { |plugin| plugin.class.plugin_name == Boto::ManagementUi::MonitorSetup::AUTH_PLUGIN }
        @frontends = app.frontends.transform_keys(&:to_s)
        @mounts = Boto::Gateway::Routing::Mounts.new(services: mounted_services(app), prefixes: mounted_prefixes,
                                                     frontends: app.frontends)
        attach_browsers
        @router = production? ? nil : Rack::URLMap.new(router_apps)
        @panel = Boto::ManagementUi::Panel.new(gateway: app, mounts: @mounts, env_name: env_name,
                                          monitor_api: -> { monitor_api }, retention: @retention_days) if panel?
        @home = Boto::ManagementUi::Panel::Home.new(panel: panel?)
      end

      # Panel is on in development and production; test keeps it off. An explicit true or false wins.
      def panel?
        @panel.nil? ? PANEL_ENVS.include?(env_name) : @panel
      end

      def monitor_store
        @lock.synchronize { @monitor_store ||= build_monitor_store }
      end

      # The JSON api of the panel's monitor tab, built on the first request to it so the store opens on use.
      def monitor_api
        @lock.synchronize do
          queries = Boto::ManagementUi::Monitor::Queries.new(store: monitor_store)
          @monitor_api ||= Boto::ManagementUi::Monitor::Api.new(queries: queries)
        end
      end

      def start
        start_in_process if development?
        @browsers.each_value(&:start)
      end

      def stop
        @retention&.stop
        @browsers.each_value(&:stop)
        Boto::Telemetry::Delivery::InProcess.unregister(@receiver) if @receiver
      end

      def call(env, app)
        return @home.call(env) if Boto::ManagementUi::Panel::Home.request?(env)
        return ingest_app.call(env) if ingest_request?(env)
        return panel_guard.call(env, @panel) if panel_request?(env)
        return @rum_paths[env["PATH_INFO"]].call(env) if @rum_paths.key?(env["PATH_INFO"])
        return app.call(env) unless @router

        response = @router.call(env)
        cascade?(response) ? app.call(env) : response
      end

      private

      def production? = @setup.production?

      def mounted_services(app) = production? ? {} : app.services

      # Production mounts nothing, so there is no prefix to honor; a prefix would name a service that is not there.
      def mounted_prefixes = production? ? {} : @prefixes

      # Production never serves the panel without the :auth of the project; development leaves it open.
      def panel_guard = production? ? @auth : OPEN

      # Checked before the URLMap so a service can never claim the panel namespace.
      def panel_request?(env)
        return false unless @panel

        path = env["PATH_INFO"].to_s
        path == Boto::ManagementUi::Panel::PATH || path.start_with?("#{Boto::ManagementUi::Panel::PATH}/")
      end

      def ingest_request?(env) = env["PATH_INFO"] == INGEST_PATH

      # Development only, and only with the telemetry gem: each frontend gets its browser side and its beacon path.
      def attach_browsers
        @browsers = development? && telemetry? ? browser_telemetries : {}
        @rum_paths = @browsers.to_h { |name, browser| [browser.rum_path, browser.receiver] }
      end

      def telemetry? = Boto::ManagementUi::BrowserTelemetry.available?

      def browser_telemetries
        @frontends.keys.to_h do |name|
          operations = project_dir && Boto::ManagementUi::BrowserTelemetry.operations_path(project_dir.to_s, name)
          [name, Boto::ManagementUi::BrowserTelemetry.new(name: name, operations_path: operations)]
        end
      end

      # A frontend with a browser side gets its own proxy, which puts the <meta> in its HTML; the rest keep the mounts'.
      def router_apps
        @mounts.entries.to_h do |name, prefix, proxy|
          browser = @browsers[name]
          front = browser && Boto::Gateway::Routing::FrontendProxy.new(@frontends.fetch(name), meta: browser.meta)
          [prefix, front || proxy]
        end
      end

      def ingest_app
        @lock.synchronize do
          @ingest ||= Boto::ManagementUi::Monitor::Ingest.new(store: monitor_store, token: @setup.token, public: @public_ingest)
        end
      end

      def build_monitor_store
        store = @setup.store(namespace: @namespace)
        start_retention(store) if production?
        store
      end

      def start_retention(store)
        days = @retention_days
        @retention = Boto::ManagementUi::Monitor::Retention.new(store: store, metrics_days: days[:metrics],
                                                           traces_days: days[:traces]).start
      end

      # The agent hands batches over in this process when the telemetry gem is loaded; without it, nothing is sent.
      def start_in_process
        return unless defined?(Boto::Telemetry::Delivery::InProcess)

        @receiver = Boto::ManagementUi::InProcessReceiver.new(store: monitor_store)
        Boto::Telemetry::Delivery::InProcess.register(@receiver)
      end

      # public_ingest: true lets a batch come through a public proxy (see Boto::ManagementUi::Monitor::Ingest).
      def configure(prefixes: {}, panel: nil, retention: nil, public_ingest: false)
        @prefixes = validate_prefixes(prefixes)
        @public_ingest = validate_public_ingest(public_ingest)
        @panel = validate_panel(panel)
        @setup = Boto::ManagementUi::MonitorSetup.new(env_name: env_name, env: env)
        @retention_days = @setup.retention_days(retention)
        # Reentrant: the ingest app opens the store through the same lock. ::Monitor, not the gem's Monitor module.
        @lock = ::Monitor.new
        @browsers = {}
        @rum_paths = {}
      end

      def validate_prefixes(prefixes)
        return prefixes if prefixes.is_a?(Hash)

        raise ArgumentError, "gateway: prefixes must be a Hash of service name to prefix, got #{prefixes.inspect}"
      end

      def validate_public_ingest(value)
        return value if BOOLEANS.include?(value)

        raise ArgumentError, "gateway: public_ingest must be true or false, got #{value.inspect}"
      end

      def validate_panel(panel)
        return panel if panel.nil? || BOOLEANS.include?(panel)

        raise ArgumentError, "gateway: panel must be true, false or nil, got #{panel.inspect}"
      end

      # URLMap answers 404 with x-cascade: pass when no prefix matches; that is the only case that goes to the gateway.
      def cascade?(response)
        response[1][CASCADE_HEADER] == CASCADE_PASS
      end
    end
  end
end
