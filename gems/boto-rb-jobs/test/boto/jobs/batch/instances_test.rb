# frozen_string_literal: true

require "test_helper"
require "json"
require_relative "../../../support/queue_fixtures"
require_relative "../../../support/batch_fixtures"

module Boto
  module Jobs
    module Batch
      # Shared by the SQLite and PostgreSQL classes: the rules that decide whether a start runs, resumes or stops.
      module InstancesTests
        def setup
          super
          @instances = Instances.new(@pool, clock: @clock)
        end

        def test_first_start_creates_the_instance_as_run_one
          record = batch_record
          start = start_instance(record)

          assert_equal :run, start.decision
          assert_equal [1, "running", record.id], [start.instance.run, start.instance.status, start.instance.job_id]
          assert_equal 1, count_rows("boto_job_instances")
        end

        def test_start_links_the_job_to_its_instance
          record = batch_record
          instance = start_instance(record).instance

          assert_equal instance.id, row(record.id)["instance_id"]
        end

        def test_params_in_another_key_order_are_the_same_instance
          first = batch_record
          instance = start_instance(first, identifying: { "a" => 1, "b" => 2 }).instance
          @instances.complete(instance, first)

          second = start_instance(batch_record, identifying: { "b" => 2, "a" => 1 })

          assert_equal [:already_completed, instance.id], [second.decision, second.instance.id]
        end

        def test_other_params_are_another_instance
          record = batch_record
          first = start_instance(record, identifying: { "day" => 1 })
          second = start_instance(record, identifying: { "day" => 2 })

          refute_equal first.instance.id, second.instance.id
          assert_equal 2, count_rows("boto_job_instances")
        end

        def test_same_job_again_resumes_the_same_run
          record = batch_record
          start_instance(record)
          again = start_instance(record.with(again: true))

          assert_equal [:resume, 1], [again.decision, again.instance.run]
        end

        def test_same_job_resumes_a_failed_instance_with_the_same_run
          record = batch_record
          instance = start_instance(record).instance
          @instances.fail(instance, record)
          again = start_instance(record)

          assert_equal [:resume, 1], [again.decision, again.instance.run]
        end

        def test_same_job_completed_is_already_completed_even_with_again
          record = batch_record
          @instances.complete(start_instance(record).instance, record)

          repeat = start_instance(record.with(again: true))

          assert_equal [:already_completed, 1], [repeat.decision, repeat.instance.run]
        end

        def test_other_job_after_completion_stops_unless_again
          first = batch_record
          @instances.complete(start_instance(first).instance, first)

          assert_equal :already_completed, start_instance(batch_record).decision
        end

        def test_other_job_again_after_completion_starts_run_two
          first = batch_record
          @instances.complete(start_instance(first).instance, first)

          second = batch_record
          start = start_instance(second.with(again: true))

          assert_equal [:run, 2, second.id], [start.decision, start.instance.run, start.instance.job_id]
        end

        def test_other_job_after_a_failure_resumes_the_same_run
          first = batch_record
          @instances.fail(start_instance(first).instance, first)

          start = start_instance(batch_record)

          assert_equal [:resume, 1], [start.decision, start.instance.run]
        end

        def test_other_job_again_after_a_failure_starts_run_two
          first = batch_record
          @instances.fail(start_instance(first).instance, first)

          start = start_instance(batch_record.with(again: true))

          assert_equal [:run, 2], [start.decision, start.instance.run]
        end

        def test_other_job_while_the_owner_still_runs_is_already_running
          first = batch_record
          start_instance(first)

          second = start_instance(batch_record)

          assert_equal [:already_running, first.id], [second.decision, second.instance.job_id]
        end

        def test_other_job_while_the_owner_is_queued_is_already_running
          first = batch_record
          start_instance(first)
          @queue.retry_later(first, wait: 60, error: ErrorInfo.from(StandardError.new))

          assert_equal :already_running, start_instance(batch_record).decision
        end

        def test_other_job_after_the_owner_completed_resumes
          first = batch_record
          start_instance(first)
          @queue.complete(first)

          assert_equal :resume, start_instance(batch_record).decision
        end

        def test_other_job_after_the_owner_was_discarded_resumes
          first = batch_record
          start_instance(first)
          @queue.discard(first)

          assert_equal :resume, start_instance(batch_record).decision
        end

        def test_other_job_after_the_owner_row_was_deleted_resumes
          first = batch_record
          start_instance(first)
          @pool.execute("DELETE FROM boto_jobs WHERE id = #{@pool.dialect.placeholder(1)}", [first.id])

          assert_equal :resume, start_instance(batch_record).decision
        end

        def test_start_with_a_lost_owner_raises_and_writes_nothing
          lost = batch_record.with(owner: "someone-else")

          assert_raises(OwnershipLost) { start_instance(lost) }
          assert_equal 0, count_rows("boto_job_instances")
        end

        def test_complete_marks_the_instance_completed
          record = batch_record
          instance = start_instance(record).instance
          completed = @instances.complete(instance, record)

          assert_equal ["completed", record.id], [completed.status, row_instance(instance.id)["job_id"]]
          assert_equal QueueFixtures::START, row_instance(instance.id)["finished_at"]
        end

        def test_fail_marks_the_instance_failed
          record = batch_record
          instance = start_instance(record).instance
          @instances.fail(instance, record)

          assert_equal "failed", row_instance(instance.id)["status"]
        end

        def test_complete_of_an_instance_another_job_took_raises
          first = batch_record
          instance = start_instance(first).instance
          @instances.fail(instance, first)
          start_instance(batch_record)

          assert_raises(OwnershipLost) { @instances.complete(instance, first) }
          assert_equal "running", row_instance(instance.id)["status"]
        end

        def test_complete_with_a_lost_owner_raises_and_changes_nothing
          record = batch_record
          instance = start_instance(record).instance

          assert_raises(OwnershipLost) { @instances.complete(instance, record.with(owner: "x")) }
          assert_equal "running", row_instance(instance.id)["status"]
        end

        def test_fail_with_a_lost_owner_raises_and_changes_nothing
          record = batch_record
          instance = start_instance(record).instance

          assert_raises(OwnershipLost) { @instances.fail(instance, record.with(owner: "x")) }
          assert_equal "running", row_instance(instance.id)["status"]
        end

        private

        def row_instance(id)
          columns, rows = @pool.select_with_columns(
            "SELECT * FROM boto_job_instances WHERE id = #{@pool.dialect.placeholder(1)}", [id]
          )
          columns.map(&:to_s).zip(rows.first).to_h
        end
      end

      class InstancesSqliteTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include BatchFixtures
        include InstancesTests

        def database_url = JobsTestHelper::SQLITE_MEMORY_URL
      end

      class InstancesPostgresTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include BatchFixtures
        include InstancesTests

        def database_url = postgres_url_or_skip
      end
    end
  end
end
