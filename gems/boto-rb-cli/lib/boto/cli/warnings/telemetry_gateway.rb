# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto run` in development: the telemetry agent hands its batches to a gateway in the same process,
      # so a solution that uses :telemetry without a gateway project monitors nothing. Only warns; the run goes on.
      class TelemetryGateway
        TELEMETRY = :telemetry
        GATEWAY_TEMPLATE = :gateway
        MESSAGE = "[boto] telemetry: no gateway in this solution, so nothing is monitored " \
                  "(boto add gateway <name> --refs ...)"

        # configuration_for: a callable that takes a project name and returns its Boto::Configuration (or raises).
        def initialize(plan:, configuration_for:)
          @plan = plan
          @configuration_for = configuration_for
        end

        def warnings
          return [] if gateway? || !telemetry?

          [MESSAGE]
        end

        private

        def gateway? = @plan.projects.any? { _1.template == GATEWAY_TEMPLATE }

        def telemetry? = @plan.projects.any? { uses_telemetry?(_1.name) }

        # A project whose configuration cannot be read is not counted: the boot reports that on its own.
        def uses_telemetry?(name)
          @configuration_for.call(name).declared?(TELEMETRY)
        rescue StandardError
          false
        end
      end
    end
  end
end
