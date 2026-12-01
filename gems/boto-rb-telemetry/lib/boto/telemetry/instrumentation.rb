# frozen_string_literal: true

module Boto
  module Telemetry
    # The official instrumentations that `instrument:` switches on, by symbol.
    module Instrumentation
      CLASSES = {
        pg: "PG", mysql2: "Mysql2", trilogy: "Trilogy", net_http: "Net::HTTP", redis: "Redis", faraday: "Faraday"
      }.freeze
      NAMESPACE = "OpenTelemetry::Instrumentation"
      GEM_PREFIX = "opentelemetry-instrumentation-"

      module_function

      # Checks the symbols and requires their gems; returns the names that the SDK's `use` expects.
      def prepare(symbols)
        symbols.map do |symbol|
          name = name_for(symbol)
          require_gem(symbol)
          name
        end
      end

      def name_for(symbol)
        constant = CLASSES.fetch(symbol) { raise unknown(symbol) }
        "#{NAMESPACE}::#{constant}"
      end

      def require_gem(symbol)
        require "#{GEM_PREFIX}#{symbol}"
      rescue LoadError
        raise ArgumentError, "telemetry: instrument #{symbol.inspect} needs gem \"#{GEM_PREFIX}#{symbol}\" in the project's Gemfile"
      end

      def unknown(symbol)
        ArgumentError.new("telemetry: unknown instrument #{symbol.inspect}, accepted: #{CLASSES.keys.join(", ")}")
      end
    end
  end
end
