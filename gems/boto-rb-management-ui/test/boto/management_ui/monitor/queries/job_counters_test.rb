# frozen_string_literal: true

require "test_helper"

module Boto
  module ManagementUi
    module Monitor
      class Queries
        class JobCountersTest < Minitest::Test
          def test_an_empty_total_has_no_ratio_and_no_nan
            summary = JobCounters.summary(JobCounters.empty)

            assert_equal 0, summary["processed"]
            assert_nil summary["failure_rate"]
            assert_nil summary["average_duration_ms"]
          end

          def test_processed_is_every_execution_and_the_duration_leaves_the_summary
            total = JobCounters.total([row(completed: 2, failed: 1, retried: 1, discarded: 0, duration_ms: 40.0),
                                       row(completed: 1, failed: 0, retried: 0, discarded: 2, duration_ms: 20.0)])
            summary = JobCounters.summary(total)

            assert_equal 7, summary["processed"]
            assert_in_delta 1 / 7.0, summary["failure_rate"]
            assert_in_delta 60 / 7.0, summary["average_duration_ms"]
            refute_includes summary, "duration_ms"
          end

          private

          def row(completed:, failed:, retried:, discarded:, duration_ms:)
            { "completed" => completed, "failed" => failed, "retried" => retried, "discarded" => discarded,
              "duration_ms" => duration_ms }
          end
        end
      end
    end
  end
end
