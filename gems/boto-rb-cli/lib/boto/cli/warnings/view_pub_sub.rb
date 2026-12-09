# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a view that subscribes gets its live updates from :pubsub, so without it the page
      # never refreshes, and so does a component. The endpoints warning (StreamPubSub) does not see views. Only warns.
      class ViewPubSub
        PUB_SUB = :pubsub
        SUBSCRIBE_CALL = :subscribe
        MESSAGE = "%<project>s: %<file>s subscribes to events, but the project does not use :pubsub, so the page " \
                  "never receives any (add plugin.use :pubsub to config/plugins.rb)"

        # configuration: the project's production Boto::Configuration, nil when unreadable (nothing to compare).
        def initialize(project:, source:, configuration:)
          @project = project
          @source = source
          @configuration = configuration
        end

        def warnings
          return [] unless @configuration && !@configuration.declared?(PUB_SUB)

          @source.view_ruby_files.select { subscribes?(_1) }.map { format(MESSAGE, project: @project, file: _1) }
        end

        private

        def subscribes?(relative)
          ViewSource.calls(@source.parse(relative)).any? do |call|
            call.receiver.nil? && call.name == SUBSCRIBE_CALL
          end
        end
      end
    end
  end
end
