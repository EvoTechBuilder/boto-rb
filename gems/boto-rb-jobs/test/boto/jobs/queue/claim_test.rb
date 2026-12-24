# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/queue_fixtures"

module Boto
  module Jobs
    class Queue
      # Shared by the SQLite and PostgreSQL classes: which jobs a claim takes, in what order, and what it writes.
      module ClaimTests
        def test_a_claim_takes_by_priority_then_run_time_then_id
          late = enqueue(priority: 1)
          by_id = enqueue
          earlier = enqueue(run_at: QueueFixtures::START - 100)

          assert_equal [earlier, by_id, late], claim.map(&:id)
        end

        def test_a_claim_takes_only_the_classes_it_names
          enqueue(job: "Other")
          mine = enqueue

          assert_equal [mine], claim(jobs: %w[Report]).map(&:id)
        end

        def test_a_job_not_yet_due_stays_until_the_clock_reaches_it
          id = enqueue(wait: 10)

          assert_empty claim
          @clock.advance(10)

          assert_equal [id], claim.map(&:id)
        end

        def test_limit_caps_the_jobs_taken
          3.times { enqueue }

          assert_equal 2, claim(limit: 2).size
        end

        def test_a_zero_limit_or_no_class_takes_nothing
          enqueue

          assert_empty claim(limit: 0)
          assert_empty claim(jobs: [])
        end

        def test_another_queue_is_not_taken
          enqueue(queue: "low")

          assert_empty claim(queue: "default")
        end

        def test_a_claimed_job_is_running_with_an_owner_and_one_more_attempt
          id = enqueue
          record = claim.first

          state = row(id).values_at("status", "owner", "attempts", "started_at", "heartbeat_at")

          assert_equal id, record.id
          assert_equal ["running", record.owner, 1, QueueFixtures::START, QueueFixtures::START], state
        end

        def test_each_claim_gets_its_own_owner_and_a_taken_job_is_not_taken_again
          enqueue
          enqueue
          first = claim(limit: 1).first
          second = claim(limit: 1).first

          refute_equal first.owner, second.owner
          assert_empty claim
        end

        def test_the_records_come_with_the_job_fields
          enqueue(priority: 3, params: '{"id":1}', again: true)
          record = claim.first

          assert_equal ["Report", "default", 3, '{"id":1}', true], [record.job, record.queue, record.priority,
                                                                    record.params, record.again]
        end
      end

      class ClaimSqliteTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include ClaimTests

        def database_url = JobsTestHelper::SQLITE_MEMORY_URL
      end

      class ClaimPostgresTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include ClaimTests

        def database_url = postgres_url_or_skip
      end
    end
  end
end
