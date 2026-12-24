# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/queue_fixtures"

module Boto
  module Jobs
    class Queue
      # Retry and delete of a failed job, shared by the SQLite and PostgreSQL classes.
      module FailedActionsTests
        def test_delete_removes_a_failed_job
          id = fail_job(enqueue)

          assert @queue.delete_failed(id, batch_jobs: [])
          assert_empty @pool.select("SELECT id FROM boto_jobs WHERE id = #{mark(1)}", [id])
        end

        def test_delete_refuses_a_job_that_is_not_failed
          %w[queued running completed].each do |status|
            id = enqueue
            set_status(id, status)

            refute @queue.delete_failed(id, batch_jobs: []), status
            assert_equal status, row(id)["status"]
          end
        end

        def test_delete_refuses_a_job_that_does_not_exist
          refute @queue.delete_failed(999_999, batch_jobs: [])
        end

        def test_delete_refuses_a_batch_by_class_and_leaves_its_checkpoint
          id = fail_job(enqueue(job: "CloseDay"))

          refute @queue.delete_failed(id, batch_jobs: ["CloseDay"])
          assert_equal "failed", row(id)["status"]
        end

        def test_delete_refuses_a_job_linked_to_a_batch_instance
          id = fail_job(enqueue)
          @pool.execute("UPDATE boto_jobs SET instance_id = #{mark(1)} WHERE id = #{mark(2)}", [7, id])

          refute @queue.delete_failed(id, batch_jobs: [])
          assert_equal 7, row(id)["instance_id"]
        end

        def test_delete_of_a_plain_job_still_works_with_batch_names_given
          id = fail_job(enqueue(job: "Report"))

          assert @queue.delete_failed(id, batch_jobs: ["CloseDay"])
        end

        def test_retry_requeues_a_failed_job_with_its_attempts_reset
          id = fail_job(enqueue)
          @pool.execute("UPDATE boto_jobs SET attempts = 3 WHERE id = #{mark(1)}", [id])

          assert @queue.retry_failed(id)
          assert_equal ["queued", 0], row(id).values_at("status", "attempts")
        end

        def test_retry_refuses_a_job_that_is_not_failed
          id = enqueue

          refute @queue.retry_failed(id)
          assert_equal "queued", row(id)["status"]
        end

        def test_retry_of_a_batch_keeps_its_instance_checkpoint
          id = fail_job(enqueue(job: "CloseDay"))
          @pool.execute("UPDATE boto_jobs SET instance_id = #{mark(1)} WHERE id = #{mark(2)}", [9, id])

          assert @queue.retry_failed(id)
          assert_equal ["queued", 9], row(id).values_at("status", "instance_id")
        end

        private

        def mark(index) = @pool.dialect.placeholder(index)

        def fail_job(id)
          set_status(id, "failed")
          id
        end

        def set_status(id, status)
          @pool.execute("UPDATE boto_jobs SET status = #{mark(1)} WHERE id = #{mark(2)}", [status, id])
        end
      end

      class FailedActionsSqliteTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include FailedActionsTests

        def database_url = JobsTestHelper::SQLITE_MEMORY_URL
      end

      class FailedActionsPostgresTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include FailedActionsTests

        def database_url = postgres_url_or_skip
      end
    end
  end
end
