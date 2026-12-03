# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: an endpoint that streams events needs :pubsub to receive them, so a project with
      # `events` and no :pubsub would hold its streams open and never send anything. Only warns; the check still passes.
      class StreamPubSub
        PUB_SUB = :pubsub
        MESSAGE = "%<project>s: an endpoint streams events but the project does not use :pubsub, " \
                  "so the streams never receive any (add plugin.use :pubsub to config/plugins.rb)"

        # endpoints: the app's endpoint classes; configuration: the production Boto::Configuration, nil when unreadable.
        def initialize(project:, endpoints:, configuration:)
          @project = project
          @endpoints = endpoints
          @configuration = configuration
        end

        def warnings
          return [] unless streams? && @configuration && !@configuration.declared?(PUB_SUB)

          [format(MESSAGE, project: @project)]
        end

        private

        def streams? = @endpoints.any?(&:events?)
      end
    end
  end
end
