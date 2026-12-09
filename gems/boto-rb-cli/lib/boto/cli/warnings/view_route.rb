# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a view reads its data through the endpoint that mirrors it, so the view needs that
      # endpoint, and the endpoint needs a route (a view without one is never reached). Only warns; the check passes.
      class ViewRoute
        VERBS = %w[get post put patch delete query].freeze
        NO_ENDPOINT_MESSAGE = "%<project>s: %<file>s has no endpoint beside it (create the mirrored file in endpoints/)"
        NO_ROUTE_MESSAGE = "%<project>s: %<endpoint>s has no route, but %<file>s renders it " \
                           "(declare one, e.g. get \"/path\")"

        def initialize(project:, source:)
          @project = project
          @source = source
        end

        def warnings = @source.views.flat_map { warnings_for(_1) }

        private

        def warnings_for(view)
          endpoint = @source.endpoint_of(view)
          return [format(NO_ENDPOINT_MESSAGE, project: @project, file: view)] unless endpoint
          return [] if routed?(endpoint)

          [format(NO_ROUTE_MESSAGE, project: @project, endpoint: endpoint, file: view)]
        end

        def routed?(relative)
          ViewSource.calls(@source.parse(relative)).any? do |call|
            call.receiver.nil? && VERBS.include?(call.name.to_s)
          end
        end
      end
    end
  end
end
