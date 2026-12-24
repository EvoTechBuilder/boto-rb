# frozen_string_literal: true

module Boto
  module Jobs
    class Runner
      # Decides which upkeep sweeps (recover, prune) are due. The first call finds them all due.
      class Sweeps
        RECOVER = 60
        PRUNE = 3600

        def initialize(clock:, every: { recover: RECOVER, prune: PRUNE })
          @clock = clock
          @every = every
          @next_at = {}
        end

        # Returns the names due now and schedules each one after its interval.
        def due
          now = @clock.call
          @every.filter_map do |name, interval|
            next if @next_at.fetch(name, now) > now

            @next_at[name] = now + interval
            name
          end
        end
      end
    end
  end
end
