# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a :rate_limit without store: counts in the MemoryStore of each process, so with
      # several production processes a client gets one limit per process, and a restart resets it. Only warns.
      class MemoryRateLimit
        RATE_LIMIT = :rate_limit
        STORE_OPTION = :store
        MEMORY_STORE = "Boto::Plugins::RateLimit::MemoryStore"
        MESSAGE = "%<project>s: :rate_limit counts in memory, so each production process counts apart and a restart " \
                  "resets the counts (use store: Boto::Redis::RateLimitStore in config/plugins.rb)"

        # configuration: the project's production Boto::Configuration; nil when it could not be evaluated.
        def initialize(project:, configuration:)
          @project = project
          @configuration = configuration
        end

        def warnings
          return [] unless @configuration&.declared?(RATE_LIMIT)
          return [] unless memory_store?

          [format(MESSAGE, project: @project)]
        end

        private

        # Without store: (or with store: nil) the plugin builds the MemoryStore.
        def memory_store?
          store = options[STORE_OPTION]
          # The security gem is not loaded here, so the class is compared by name.
          store.nil? || store.class.name == MEMORY_STORE # rubocop:disable Style/ClassEqualityComparison
        end

        def options = @configuration.options_of(RATE_LIMIT) || {}
      end
    end
  end
end
