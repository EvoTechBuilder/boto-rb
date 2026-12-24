# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: with more queue slots than connections in the production pool, jobs that hold one (a
      # batch writing a chunk) make the others wait, and a wait past the checkout timeout fails them.
      class JobsPool
        PLUGIN = :jobs
        QUEUES_OPTION = :queues
        DEFAULT_QUEUES = { default: 5 }.freeze
        MESSAGE = "%<project>s: the queues of :jobs run up to %<slots>s jobs at once, but the production pool has " \
                  "%<pool>s connections (raise pool: in config/database.yml)"

        # configuration: the project's production Boto::Configuration, nil when it could not be evaluated;
        # pool: the production pool size, nil when it is unknown.
        def initialize(project:, configuration:, pool:)
          @project = project
          @configuration = configuration
          @pool = pool
        end

        def warnings
          return [] unless @configuration&.declared?(PLUGIN) && @pool
          return [] if slots <= @pool

          [format(MESSAGE, project: @project, slots: slots, pool: @pool)]
        end

        private

        def slots = queues.values.sum

        def queues = @configuration.options_of(PLUGIN)&.fetch(QUEUES_OPTION, nil) || DEFAULT_QUEUES
      end
    end
  end
end
