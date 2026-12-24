# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/queue_fixtures"

module Boto
  module Jobs
    class Queue
      # Shared by the SQLite and PostgreSQL classes: what enqueue writes and what a conflict does.
      module EnqueueTests
        def test_enqueue_returns_the_id_of_a_queued_job
          id = enqueue

          assert_kind_of Integer, id
          assert_equal ["queued", QueueFixtures::START], row(id).values_at("status", "run_at")
        end

        def test_wait_delays_the_run_time_from_the_database_clock
          id = enqueue(wait: 30)

          assert_equal QueueFixtures::START + 30, row(id)["run_at"]
        end

        def test_a_given_run_at_is_used_as_it_is
          assert_equal 5_000, row(enqueue(run_at: 5_000))["run_at"]
        end

        def test_a_repeated_schedule_slot_returns_nil_and_keeps_one_row
          first = enqueue(scheduled_for: 60)

          assert_nil enqueue(scheduled_for: 60)
          assert_equal [first], @pool.select("SELECT id FROM boto_jobs").flatten
        end

        def test_a_repeated_slot_does_not_abort_an_open_transaction
          @pool.transaction do
            enqueue(scheduled_for: 60)
            assert_nil enqueue(scheduled_for: 60)
            enqueue(scheduled_for: 120)
          end

          assert_equal 2, count_jobs
        end

        def test_a_transaction_that_rolls_back_leaves_no_job
          assert_raises(RuntimeError) do
            @pool.transaction do
              enqueue
              raise "boom"
            end
          end

          assert_equal 0, count_jobs
        end

        def test_a_committed_transaction_keeps_the_job
          @pool.transaction { enqueue }

          assert_equal 1, count_jobs
        end

        def test_again_is_stored_as_a_flag
          assert_same true, record_of(enqueue(again: true)).again
        end

        private

        def count_jobs = @pool.select("SELECT COUNT(*) FROM boto_jobs").first.first

        def record_of(id)
          columns, rows = @pool.select_with_columns(
            "SELECT #{Sql.record_columns} FROM boto_jobs WHERE id = #{@pool.dialect.placeholder(1)}", [id]
          )
          Record.from_row(columns, rows.first)
        end
      end

      class EnqueueSqliteTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include EnqueueTests

        def database_url = JobsTestHelper::SQLITE_MEMORY_URL
      end

      class EnqueuePostgresTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include EnqueueTests

        def database_url = postgres_url_or_skip
      end
    end
  end
end
