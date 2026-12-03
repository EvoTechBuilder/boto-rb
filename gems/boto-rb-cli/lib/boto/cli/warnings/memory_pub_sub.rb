# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: the :pubsub without store: keeps events in a MemoryStore of each process, so with
      # several production processes a published event never reaches the streams of the others. Only warns.
      # The process count comes from BOTO_PROCESSES in the production env only: --processes is not known here.
      class MemoryPubSub
        PUB_SUB = :pubsub
        STORE_OPTION = :store
        PROCESSES_VARIABLE = "BOTO_PROCESSES"
        AUTO = "auto"
        SINGLE_PROCESS = 1
        MESSAGE = "%<project>s: :pubsub has no store:, so each process keeps its own events in memory and streams " \
                  "miss the events published by the other processes (production sets BOTO_PROCESSES=%<value>s; " \
                  "use store: Boto::Redis::PubSubStore in config/plugins.rb)"

        # configuration: the project's production Boto::Configuration; nil when it could not be evaluated.
        def initialize(project:, configuration:)
          @project = project
          @configuration = configuration
        end

        def warnings
          return [] unless @configuration&.declared?(PUB_SUB)
          return [] if @configuration.options_of(PUB_SUB).key?(STORE_OPTION)
          return [] unless several_processes?

          [format(MESSAGE, project: @project, value: processes)]
        end

        private

        def processes = @configuration.env&.[](PROCESSES_VARIABLE)

        def several_processes?
          value = processes
          value == AUTO || value.to_i > SINGLE_PROCESS
        end
      end
    end
  end
end
