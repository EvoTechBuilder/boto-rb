# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/queue_fixtures"

module Boto
  module Jobs
    class Queue
      # Shared by the SQLite and PostgreSQL classes: the jobs of a process that died, and the pruning of old rows.
      module RecoveryTests
        SILENT = Recovery::STALE_AFTER + 1

        def test_a_silent_job_goes_back_to_the_queue_and_keeps_its_attempt_count
          id = enqueue
          claim
          @clock.advance(SILENT)

          assert_equal 1, recovery.recover
          assert_equal ["queued", 1, 0, nil], row(id).values_at("status", "deaths", "attempts", "owner")
        end

        def test_a_job_with_a_recent_heartbeat_is_left_alone
          enqueue
          claim
          @clock.advance(Recovery::STALE_AFTER)

          assert_equal 0, recovery.recover
        end

        def test_the_third_death_fails_the_job_for_good
          id = enqueue
          Recovery::MAX_DEATHS.times do
            claim
            @clock.advance(SILENT)
            recovery.recover
          end

          assert_equal ["failed", "Boto::Jobs::ProcessDied", QueueFixtures::START + (Recovery::MAX_DEATHS * SILENT)],
                       row(id).values_at("status", "error_class", "finished_at")
        end

        def test_a_death_replaces_the_error_of_an_earlier_attempt
          id = enqueue
          @queue.retry_later(claim.first, wait: 0, error: error_info)
          claim
          @clock.advance(SILENT)
          recovery.recover

          assert_equal ["Boto::Jobs::ProcessDied", nil, nil],
                       row(id).values_at("error_class", "error_code", "error_location")
        end

        def test_two_sweeps_do_not_count_the_same_death_twice
          id = enqueue
          claim
          @clock.advance(SILENT)

          assert_equal [1, 0], [recovery.recover, recovery.recover]
          assert_equal 1, row(id)["deaths"]
        end

        def test_prune_removes_old_finished_jobs_and_keeps_failed_ones
          enqueue
          @queue.complete(claim.first)
          failed = enqueue
          @queue.fail(claim.first, error: error_info)
          @clock.advance(Recovery::PRUNE_AFTER + 1)

          assert_equal 1, recovery.prune
          assert_equal [failed], @pool.select("SELECT id FROM boto_jobs").flatten
        end

        def test_prune_keeps_the_jobs_finished_inside_the_window
          enqueue
          @queue.complete(claim.first)
          @clock.advance(Recovery::PRUNE_AFTER)

          assert_equal 0, recovery.prune
        end

        def test_prune_takes_at_most_the_limit
          3.times do
            enqueue
            @queue.complete(claim.first)
          end
          @clock.advance(Recovery::PRUNE_AFTER + 1)

          assert_equal 2, recovery.prune(limit: 2)
        end

        def test_a_released_job_does_not_spend_an_attempt
          id = enqueue
          @queue.release(claim.first)

          assert_equal 0, row(id)["attempts"]
        end

        private

        def recovery = Recovery.new(@pool, clock: @clock)

        def error_info = ErrorInfo.new(error_class: "Boto::Job::Failed", code: "X", location: "a:1")
      end

      class RecoverySqliteTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include RecoveryTests

        def database_url = JobsTestHelper::SQLITE_MEMORY_URL
      end

      class RecoveryPostgresTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include RecoveryTests

        def database_url = postgres_url_or_skip
      end
    end
  end
end
