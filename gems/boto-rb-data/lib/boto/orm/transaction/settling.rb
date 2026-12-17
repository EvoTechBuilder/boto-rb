# frozen_string_literal: true

module Boto
  module Orm
    class Transaction
      # What a level's hooks become when it ends: a released savepoint hands them up, the outermost level runs them
      # once the connection is back in the pool, and any other level runs them at once.
      module Settling
        private

        def settle(frame, parent, outcome)
          if outcome == :release
            @hold.hooks = parent ? parent.absorb(frame) : frame
          elsif @outermost
            @deferred = [frame, outcome]
          else
            run(frame, outcome)
          end
        end

        def run_deferred
          return unless @deferred

          frame, outcome = @deferred
          run(frame, outcome)
        end

        def run(frame, outcome)
          outcome == :commit ? frame.run_commits : frame.run_rollbacks(@pool.error_output)
        end
      end
    end
  end
end
