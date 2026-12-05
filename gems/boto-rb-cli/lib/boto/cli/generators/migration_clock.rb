# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # The clock of a new migration: never at or before the project's newest one, so two migrations generated in
      # the same second keep the order they were made in (the migrator runs them by version).
      class MigrationClock
        def initialize(clock, latest:)
          @clock = clock
          @latest = latest
        end

        def now
          time = @clock.now.utc
          @latest && time <= @latest ? @latest + 1 : time
        end
      end
    end
  end
end
