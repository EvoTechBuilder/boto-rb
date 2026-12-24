# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/chunk_fixtures"

module Boto
  module Jobs
    module Batch
      class FaultPolicyTest < Minitest::Test
        include ChunkFixtures

        def policy(error_policy: Boto::Job::ErrorPolicy.new, skip_policy: nil)
          FaultPolicy.new(error_policy:, skip_policy:)
        end

        def test_retry_wait_follows_the_retry_rule_until_its_attempts_run_out
          error_policy = Boto::Job::ErrorPolicy.new.retry_on(TransientError, attempts: 3, wait: 2)
          fault = policy(error_policy:)

          assert_equal 2, fault.retry_wait(TransientError.new, 1)
          assert_equal 4, fault.retry_wait(TransientError.new, 2)
          assert_nil fault.retry_wait(TransientError.new, 3)
        end

        def test_an_error_without_a_retry_rule_is_not_retried
          assert_nil policy.retry_wait(TransientError.new, 1)
        end

        def test_the_never_repeated_errors_are_not_retried_even_under_a_catch_all_rule
          error_policy = Boto::Job::ErrorPolicy.new.retry_on(StandardError, attempts: 5)

          assert_nil policy(error_policy:).retry_wait(Boto::Jobs::OwnershipLost.new, 1)
          assert_nil policy(error_policy:).retry_wait(Boto::Job::SourceChanged.new, 1)
        end

        def test_a_skip_needs_a_skip_rule_that_covers_the_error
          fault = policy(skip_policy: Boto::Job::SkipPolicy.new([ProbeError], 3))

          assert fault.skippable?(ProbeError.new)
          refute fault.skippable?(TransientError.new)
          refute policy.skippable?(ProbeError.new)
        end

        def test_the_never_skipped_errors_are_not_skippable_under_a_catch_all_rule
          fault = policy(skip_policy: Boto::Job::SkipPolicy.new([StandardError], 3))

          refute fault.skippable?(Boto::Jobs::OwnershipLost.new)
          refute fault.skippable?(Boto::Job::SourceChanged.new)
          refute fault.skippable?(CSV::MalformedCSVError.new("bad", 1))
        end

        def test_the_limit_admits_the_total_and_refuses_the_one_after
          fault = policy(skip_policy: Boto::Job::SkipPolicy.new([ProbeError], 2))

          assert fault.within_limit?(2)
          refute fault.within_limit?(3)
        end
      end
    end
  end
end
