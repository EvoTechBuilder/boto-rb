# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a project that uses :telemetry sends its batches to the management ui only when
      # production sets BOTO_MONITOR_URL. Without it the agent collects nothing, so this warns and the check still passes.
      class MonitorUrl
        TELEMETRY = :telemetry
        URL_VARIABLE = "BOTO_MONITOR_URL"
        MESSAGE = "[boto] %<project>s: uses :telemetry but production has no %<variable>s, so it collects nothing; " \
                  "set the management ui address (e.g. BOTO_MONITOR_URL=http://management-ui:3000)"

        # configuration: the project's production Boto::Configuration; nil when it could not be evaluated.
        def initialize(project:, configuration:)
          @project = project
          @configuration = configuration
        end

        def warnings
          return [] unless @configuration&.declared?(TELEMETRY)
          return [] if @configuration.env&.key?(URL_VARIABLE)

          [format(MESSAGE, project: @project, variable: URL_VARIABLE)]
        end
      end
    end
  end
end
