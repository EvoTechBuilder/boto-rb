# frozen_string_literal: true

module Boto
  module Telemetry
    # Checks the :telemetry plugin options when the plugin is built, so a wrong type fails at boot.
    module Options
      PROPAGATIONS = [HttpSpans::ALL, HttpSpans::NONE].freeze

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
    end
  end
end
