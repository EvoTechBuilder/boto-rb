# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: :telemetry with browser: { sample: 1.0 } in production measures every visit. Each page
      # then posts to the spa's server, which adds load with no real gain in precision. Only warns.
      class BrowserSample
        TELEMETRY = :telemetry
        FULL_SAMPLE = 1.0
        MESSAGE = "[boto] %<project>s: :telemetry samples every browser visit in production " \
                  "(browser: { sample: 1.0 }); " \
                  "a fraction such as 0.1 (the default) is enough and loads the server less"

        # configuration: the project's production Boto::Configuration; nil when it could not be evaluated.
        def initialize(project:, configuration:)
          @project = project
          @configuration = configuration
        end

        def warnings
          browser = @configuration&.options_of(TELEMETRY)&.fetch(:browser, nil)
          return [] unless browser.is_a?(Hash) && browser[:sample] == FULL_SAMPLE

          [format(MESSAGE, project: @project)]
        end
      end
    end
  end
end
