# frozen_string_literal: true

module Boto
  module Telemetry
    # Checks the :telemetry plugin options when the plugin is built, so a wrong type fails at boot.
    module Options
      PROPAGATIONS = [Instrumentation::HttpSpans::ALL, Instrumentation::HttpSpans::NONE].freeze
      BROWSER_KEYS = %i[sample trace_sample routes].freeze
      DEVELOPMENT_SAMPLE = 1.0
      PRODUCTION_SAMPLE = 0.1
      DEFAULT_TRACE_SAMPLE = 0.01
      DEFAULT_ROUTES = 200

      module_function

      def list(name, value)
        return value if value.is_a?(Array)

        raise ArgumentError, "telemetry: #{name} must be an Array, got #{value.inspect}"
      end

      def boolean(name, value)
        return value if [true, false].include?(value)

        raise ArgumentError, "telemetry: #{name} must be true or false, got #{value.inspect}"
      end

      def threshold(name, value)
        return value if value == false || (value.is_a?(Integer) && value >= 2)

        raise ArgumentError, "telemetry: #{name} must be false or an Integer of 2 or more, got #{value.inspect}"
      end

      def propagation(name, value)
        return value if PROPAGATIONS.include?(value) || value.is_a?(Array)

        raise ArgumentError, "telemetry: #{name} must be :all, :none or an Array of hosts, got #{value.inspect}"
      end

      # nil (or false) turns the browser side off. The sample default depends on the environment: every page in
      # development, a tenth elsewhere.
      def browser_settings(value, development:)
        return nil if value.nil? || value == false
        raise ArgumentError, "telemetry: browser must be a Hash, got #{value.inspect}" unless value.is_a?(Hash)

        unknown = value.keys - BROWSER_KEYS
        raise ArgumentError, "telemetry: unknown browser option #{unknown.first.inspect}" unless unknown.empty?

        {
          sample: fraction(:sample, value.fetch(:sample, development ? DEVELOPMENT_SAMPLE : PRODUCTION_SAMPLE)),
          trace_sample: fraction(:trace_sample, value.fetch(:trace_sample, DEFAULT_TRACE_SAMPLE)),
          routes: positive_integer(:routes, value.fetch(:routes, DEFAULT_ROUTES))
        }
      end

      def fraction(name, value)
        return value.to_f if value.is_a?(Numeric) && value.between?(0, 1)

        raise ArgumentError, "telemetry: browser #{name} must be a number between 0 and 1, got #{value.inspect}"
      end

      def positive_integer(name, value)
        return value if value.is_a?(Integer) && value.positive?

        raise ArgumentError, "telemetry: browser #{name} must be a positive Integer, got #{value.inspect}"
      end
    end
  end
end
