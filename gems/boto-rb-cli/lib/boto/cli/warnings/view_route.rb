# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a page with no route is never reached, and the view DSL would refuse it at boot.
      # Only warns; the check still passes.
      class ViewRoute
        VERBS = %w[get post put patch delete query].freeze
        MESSAGE = "%<project>s: %<file>s defines a view without a route (declare one, e.g. get \"/path\"; " \
                  "only a file in a folder whose name starts with _ needs no route)"

        def initialize(project:, source:)
          @project = project
          @source = source
        end

        def warnings
          @source.pages.reject { routed?(_1) }.map { format(MESSAGE, project: @project, file: @source.display(_1)) }
        end

        private

        def routed?(relative)
          ViewSource.calls(@source.parse(relative)).any? do |call|
            call.receiver.nil? && VERBS.include?(call.name.to_s)
          end
        end
      end
    end
  end
end
