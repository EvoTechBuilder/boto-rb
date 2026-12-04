# frozen_string_literal: true

require "json"

module Boto
  module ManagementUi
    # The browser side of a frontend in development. Its beacons (POST /<name>/_boto/rum) are taken by a receiver of
    # this process and handed to the gateway's monitor, as the services' agents do. Built only with the telemetry gem.
    class BrowserTelemetry
      RUM_PATH = "/_boto/rum"
      OPERATIONS_FILE = %w[public .boto operations.json].freeze
      DEVELOPMENT = "development"
      SLOW = 0.5
      RUM_LIMIT = 60
      RUM_PERIOD = 60

      # The telemetry gem is optional: loaded when the bundle has it, and without it there is no browser side.
      def self.available?
        return true if defined?(Boto::Telemetry::Browser::Receiver)

        require "boto/telemetry"
        true
      rescue LoadError
        false
      end

      # The spa's operations.json sits beside the gateway's project dir (apps/<gateway> and apps/<spa>).
      def self.operations_path(gateway_dir, name) = File.join(File.dirname(gateway_dir), name, *OPERATIONS_FILE)

      # The spa's own project dir, as the run's telemetry plugin knows it; nil when the app has none.
      def self.project_operations_path(project_dir) = project_dir && File.join(project_dir.to_s, *OPERATIONS_FILE)

      attr_reader :name, :agent, :receiver

      def initialize(name:, operations_path: nil)
        @name = name
        @started = false
        @agent = build_agent
        @receiver = build_receiver(operations_path)
      end

      def rum_path = "/#{name}#{RUM_PATH}"

      # The content of the <meta> the spa reads, with the development defaults of the telemetry plugin.
      def meta
        JSON.generate(endpoint: rum_path, sample: Boto::Telemetry::Options::DEVELOPMENT_SAMPLE,
                      traceSample: Boto::Telemetry::Options::DEFAULT_TRACE_SAMPLE)
      end

      def start
        return if @started

        @started = true
        @agent.start
      end

      def stop
        return unless @started

        @started = false
        @agent.stop
      end

      def flush = @agent.flush

      private

      # No server routes: the agent only carries the browser series of this spa.
      def build_agent
        Boto::Telemetry::Agent.new(
          service: name, routes: [], sampler: Boto::Telemetry::Tracing::Sampler.new(sample: 0.0, slow: SLOW),
          delivery: Boto::Telemetry::Delivery::Destination.new(env: {}, env_name: DEVELOPMENT).build, project_dir: "",
          boto_version: Boto::VERSION, pool: Boto::Telemetry::Metrics::DatabasePool.new(nil),
          browser_routes: Boto::Telemetry::Options::DEFAULT_ROUTES
        )
      end

      def build_receiver(operations_path)
        Boto::Telemetry::Browser::Receiver.new(
          collector: @agent.browser, operations: Boto::Telemetry::Browser::Operations.read(operations_path),
          filter: Boto::Telemetry::Filter.new, client_ip: Boto::ClientIp.new,
          limiter: Boto::Telemetry::Browser::RateWindow.new(limit: RUM_LIMIT, period: RUM_PERIOD)
        )
      end
    end
  end
end
