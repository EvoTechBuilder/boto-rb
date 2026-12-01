# frozen_string_literal: true

module Boto
  module Telemetry
    # Checks the :telemetry plugin options when the plugin is built, so a wrong type fails at boot.
    module Options
      module_function

      def list(name, value)
        return value if value.is_a?(Array)

        raise ArgumentError, "telemetry: #{name} must be an Array, got #{value.inspect}"
      end

      def boolean(name, value)
        return value if [true, false].include?(value)

        raise ArgumentError, "telemetry: #{name} must be true or false, got #{value.inspect}"
      end
    end
  end
end
