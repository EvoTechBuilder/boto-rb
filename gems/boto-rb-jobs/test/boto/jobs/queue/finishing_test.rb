# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/queue_fixtures"

module Boto
  module Jobs
    class Queue
      # Shared by the SQLite and PostgreSQL classes: each end of a claimed job, and the owner check that guards it.
      module FinishingTests
        FailedResult = Struct.new(:code, :message)

        def test_complete_finishes_the_job_and_clears_the_error_of_an_earlier_retry
          id = enqueue
          @queue.retry_later(claim.first, wait: 0, error: error_info)

          assert @queue.complete(claim.first)
          state = row(id).values_at("status", "finished_at", "error_class")

          assert_equal ["completed", QueueFixtures::START, nil], state
        end

        def test_a_worker_that_lost_the_job_changes_nothing
          id = enqueue
          record = claim.first

          refute @queue.complete(record.with(owner: "someone-else"))
          assert_equal "running", row(id)["status"]
        end

        def test_a_finished_job_cannot_be_finished_again
          enqueue
          record = claim.first
          @queue.complete(record)

          refute @queue.discard(record)
        end

        def test_discard_keeps_the_error_when_given
          id = enqueue
          record = claim.first

          assert @queue.discard(record, error: error_info)
          assert_equal ["discarded", "Boto::Job::Failed", "CARD_DECLINED"], row(id).values_at("status", "error_class",
                                                                                              "error_code")
        end

        def test_fail_records_the_error_info
          id = enqueue
          record = claim.first

          assert @queue.fail(record, error: error_info)
          assert_equal ["failed", "app/jobs/report.rb:3"], row(id).values_at("status", "error_location")
        end

        def test_retry_later_queues_the_job_after_the_wait_rounded_up
          id = enqueue
          record = claim.first

          assert @queue.retry_later(record, wait: 2.5, error: error_info)
          assert_equal ["queued", QueueFixtures::START + 3, nil], row(id).values_at("status", "run_at", "owner")
        end

        def test_retry_later_is_not_due_until_the_wait_passes
          enqueue
          @queue.retry_later(claim.first, wait: 5, error: error_info)

          assert_empty claim
          @clock.advance(5)

          assert_equal 1, claim.size
        end

        def test_release_gives_the_job_back_now_without_spending_an_attempt
          id = enqueue
          record = claim.first

          assert @queue.release(record)
          assert_equal ["queued", QueueFixtures::START, 0], row(id).values_at("status", "run_at", "attempts")
        end

        private

        def error_info
          failure = FailedResult.new("CARD_DECLINED", "card 4111 declined")
          ErrorInfo.new(error_class: "Boto::Job::Failed", code: failure.code, location: "app/jobs/report.rb:3")
        end
      end

      class FinishingSqliteTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include FinishingTests

        def database_url = JobsTestHelper::SQLITE_MEMORY_URL
      end

      class FinishingPostgresTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include FinishingTests

        def database_url = postgres_url_or_skip
      end
    end
  end
end
