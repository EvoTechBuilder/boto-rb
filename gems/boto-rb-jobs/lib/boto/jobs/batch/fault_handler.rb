# frozen_string_literal: true

module Boto
  module Jobs
    module Batch
      # Applies the step's fault rules to one operation: a failure covered by retry_on runs the operation again after
      # the wait; a failure covered by skip_on is counted as a skip, within the limit.
      class FaultHandler
        def initialize(policy:, sleeper:)
          @policy = policy
          @sleeper = sleeper
        end

        # Runs the block until it succeeds or its failure is no longer retried. Each new try counts in the tally.
        def attempt(tally)
          failures = 0
          begin
            yield
          rescue StandardError => e
            failures += 1
            wait = @policy.retry_wait(e, failures)
            raise unless wait

            tally.retry_attempt
            @sleeper.call(wait)
            retry
          end
        end

        def skippable?(error) = @policy.skippable?(error)

        # Counts the failure as a skip, or raises it again when skip_on does not cover it or the limit would be passed.
        def skip(error, tally)
          raise error unless skippable?(error) && @policy.within_limit?(tally.skipped_total + 1)

          tally.skip_item
        end
      end
    end
  end
end
