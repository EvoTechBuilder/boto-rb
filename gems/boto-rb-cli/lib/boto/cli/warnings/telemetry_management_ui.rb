# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto run` in development: the telemetry agent hands its batches to the management ui companion,
      # so a solution that uses :telemetry without that gem in the bundle monitors nothing. Only warns; the run goes on.
      class TelemetryManagementUi
        TELEMETRY = :telemetry
        MANAGEMENT_UI = :management_ui
        MESSAGE = "[boto] telemetry: no management ui in the bundle, so nothing is monitored " \
                  "(add the boto-rb-management-ui gem to a Gemfile)"

        # companions: the names of the companions the bundle ships (Boto::CLI::Companion.all).
        # configuration_for: a callable that takes a project name and returns its Boto::Configuration (or raises).
        def initialize(plan:, companions:, configuration_for:)
          @plan = plan
          @companions = companions
          @configuration_for = configuration_for
        end

        def warnings
          return [] if management_ui? || !telemetry?

          [MESSAGE]
        end

        private

        def management_ui? = @companions.include?(MANAGEMENT_UI)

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
