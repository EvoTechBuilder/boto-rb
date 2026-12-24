# frozen_string_literal: true

require "test_helper"
require "json"
require_relative "../../../support/queue_fixtures"
require_relative "../../../support/batch_fixtures"

module Boto
  module Jobs
    module Batch
      # Shared by the SQLite and PostgreSQL classes: the steps of an instance's run, and what each write keeps.
      module StepRecordsTests
        class Rollback < StandardError; end

        CHECKPOINT = {
          "n" => 1, "ratio" => 1.5, "name" => "x", "ok" => true, "none" => nil,
          "list" => [1, "a", nil], "nested" => { "k" => [{ "z" => 2 }] }
        }.freeze

        def test_start_creates_a_running_step
          record = batch_record
          step = steps.start(start_instance(record).instance, record, name: "read", position: 1)

          assert_equal ["running", 1, 0, nil], [step.status, step.position, step.read_count, step.checkpoint]
        end

        def test_start_resumes_with_counters_checkpoint_and_no_error
          record = batch_record
          instance = start_instance(record).instance
          step = steps.start(instance, record, name: "read", position: 1)
          saved = steps.save(step, record, checkpoint: { "offset" => 10 }, read_count: 10, written_count: 8)
          steps.fail(saved, record, error: ErrorInfo.from(StandardError.new))

          resumed = steps.start(instance, record, name: "read", position: 1)

          assert_equal ["running", 10, 8, { "offset" => 10 }],
                       [resumed.status, resumed.read_count, resumed.written_count, resumed.checkpoint]
          assert_equal [nil, nil, nil], error_columns(resumed.id)
        end

        def test_restart_zeroes_counters_and_checkpoint
          record = batch_record
          instance = start_instance(record).instance
          step = steps.start(instance, record, name: "read", position: 1)
          steps.save(step, record, checkpoint: { "offset" => 10 }, read_count: 10)

          restarted = steps.start(instance, record, name: "read", position: 1, restart: true)

          assert_equal [0, nil], [restarted.read_count, restarted.checkpoint]
        end

        def test_save_writes_absolute_counters_and_keeps_the_others
          record = batch_record
          instance = start_instance(record).instance
          step = steps.start(instance, record, name: "read", position: 1)
          first = steps.save(step, record, checkpoint: nil, read_count: 5, skipped_count: 2)
          saved = steps.save(first, record, checkpoint: nil, written_count: 3)

          assert_equal [5, 2, 3], [saved.read_count, saved.skipped_count, saved.written_count]
        end

        def test_unknown_counter_is_an_argument_error
          record = batch_record
          step = steps.start(start_instance(record).instance, record, name: "read", position: 1)

          assert_raises(ArgumentError) { steps.save(step, record, checkpoint: nil, bogus: 1) }
        end

        def test_checkpoint_with_several_types_comes_back_the_same
          record = batch_record
          instance = start_instance(record).instance
          step = steps.start(instance, record, name: "read", position: 1)
          steps.save(step, record, checkpoint: CHECKPOINT)

          assert_equal CHECKPOINT, steps.find(instance, "read").checkpoint
        end

        def test_complete_marks_the_step_completed
          record = batch_record
          step = steps.start(start_instance(record).instance, record, name: "read", position: 1)

          assert_equal "completed", steps.complete(step, record).status
        end

        def test_fail_keeps_the_error_class_and_no_message
          record = batch_record
          step = steps.start(start_instance(record).instance, record, name: "read", position: 1)

          failed = steps.fail(step, record, error: ErrorInfo.from(StandardError.new("token=secret")))

          assert_equal "failed", failed.status
          assert_equal ["StandardError", nil, nil], error_columns(failed.id)
        end

        def test_a_run_keeps_its_steps_when_another_run_starts
          first = batch_record
          instance = start_instance(first).instance
          steps.complete(steps.start(instance, first, name: "read", position: 1), first)
          instances.fail(instance, first)

          second = start_instance(batch_record.with(again: true))
          assert_equal [:run, 2], [second.decision, second.instance.run]
          assert_nil steps.find(second.instance, "read")
          assert_equal "completed", steps.find(instance, "read").status
        end

        def test_lost_ownership_raises_and_changes_nothing
          record = batch_record
          instance = start_instance(record).instance
          step = steps.start(instance, record, name: "read", position: 1)
          before = steps.find(instance, "read")
          lost = record.with(owner: "someone-else")

          assert_raises(OwnershipLost) { steps.start(instance, lost, name: "write", position: 2) }
          assert_raises(OwnershipLost) { steps.save(step, lost, checkpoint: { "n" => 1 }, read_count: 1) }
          assert_raises(OwnershipLost) { steps.complete(step, lost) }
          assert_raises(OwnershipLost) { steps.fail(step, lost, error: ErrorInfo.from(StandardError.new)) }
          assert_equal before, steps.find(instance, "read")
          assert_nil steps.find(instance, "write")
        end

        def test_save_inside_a_rolled_back_transaction_leaves_nothing
          record = batch_record
          instance = start_instance(record).instance
          step = steps.start(instance, record, name: "read", position: 1)

          assert_raises(Rollback) do
            @pool.transaction do
              steps.save(step, record, checkpoint: { "n" => 5 }, read_count: 5)
              raise Rollback
            end
          end

          kept = steps.find(instance, "read")

          assert_equal [0, nil], [kept.read_count, kept.checkpoint]
        end

        private

        def error_columns(id)
          _columns, rows = @pool.select_with_columns(
            "SELECT error_class, error_code, error_location FROM boto_job_steps " \
            "WHERE id = #{@pool.dialect.placeholder(1)}", [id]
          )
          rows.first
        end
      end

      class StepRecordsSqliteTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include BatchFixtures
        include StepRecordsTests

        def database_url = JobsTestHelper::SQLITE_MEMORY_URL
      end

      class StepRecordsPostgresTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include BatchFixtures
        include StepRecordsTests

        def database_url = postgres_url_or_skip
      end
    end
  end
end
