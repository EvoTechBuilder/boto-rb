# frozen_string_literal: true

require "csv"

module Boto
  module Jobs
    module Batch
      # The rules a chunk applies to a failure: retry it, skip it, or let it end the step. Some failures are never
      # repeated nor skipped, because doing either would hide what they report.
      class FaultPolicy
        NEVER_REPEATED_OR_SKIPPED = [CSV::MalformedCSVError, Boto::Job::SourceChanged, Boto::Jobs::OwnershipLost].freeze

        def initialize(error_policy:, skip_policy:)
          @error_policy = error_policy
          @skip_policy = skip_policy
        end

        # The wait before the next try, or nil when the failure is not retried. `attempt` counts the failed tries.
        def retry_wait(error, attempt)
          return if never?(error)

          decision = @error_policy.decide(error, attempt:)
          decision.wait if decision.action == Boto::Job::ErrorPolicy::RETRY
        end

        def skippable?(error)
          return false if @skip_policy.nil? || never?(error)

          @skip_policy.skippable?(error)
        end

        # `total` is the number of skips the step has once this one is counted.
        def within_limit?(total) = total <= @skip_policy.limit

        private

        def never?(error) = NEVER_REPEATED_OR_SKIPPED.any? { error.is_a?(it) }
      end
    end
  end
end
