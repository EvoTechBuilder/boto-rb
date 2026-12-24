# frozen_string_literal: true

require "test_helper"
require "json"
require "stringio"
require_relative "../../../support/queue_fixtures"
require_relative "../../../support/batch_test_jobs"

module Boto
  module Jobs
    module Batch
      # A batch job run by the Executor on a real queue: what the steps leave in the probe table, and what each run
      # does to the queue, the instance and the steps. Shared by the SQLite and PostgreSQL classes.
      module BatchExecutorTests
        include BatchTestJobs

        PAIR = "BatchTestJobs::Pair"
        RESTARTABLE = "BatchTestJobs::Restartable"
        RETRYING = "BatchTestJobs::Retrying"
        NOTIFYING = "BatchTestJobs::Notifying"
        DAY = { day: "2026-12-24" }.freeze
        ALL_ITEMS = (LOAD_ITEMS + PUBLISH_ITEMS).freeze
        STOP_AFTER = 0.05

        def setup
          super
          BatchTestJobs.reset
          BatchTestJobs.pool = @pool
          @pool.execute("CREATE TABLE batch_probe (name TEXT NOT NULL)")
          @output = StringIO.new
        end

        def teardown
          @pool.execute("DROP TABLE IF EXISTS batch_probe")
          super
        end

        def test_two_steps_run_in_order_and_complete_the_instance
          assert_equal :completed, run_once(PAIR).status

          assert_equal [%w[a b], %w[c d], %w[e], %w[p], %w[q]], BatchTestJobs.writes
          assert_equal ALL_ITEMS.sort, names
          assert_equal ["completed"], statuses("boto_job_instances")
          assert_equal [["BatchTestJobs::LoadStep", "completed"], ["BatchTestJobs::PublishStep", "completed"]],
                       step_statuses
        end

        def test_a_failed_second_chunk_resumes_from_its_checkpoint_on_the_next_run
          fail_once_on(%w[q])

          outcome = run_once(PAIR)
          assert_equal [:failed, "BatchTestJobs::ProbeError"], [outcome.status, outcome.error.error_class]

          assert_equal :completed, run_once(PAIR).status
          assert_equal [%w[a b], %w[c d], %w[e], %w[p], %w[q]], BatchTestJobs.writes
          assert_equal ALL_ITEMS.sort, names
        end

        def test_a_completed_step_is_skipped_unless_it_allows_a_restart
          fail_once_on(%w[q])
          run_once(RESTARTABLE)

          assert_equal :completed, run_once(RESTARTABLE).status
          assert_equal [%w[a b], %w[c d], %w[e], %w[p], %w[a b], %w[c d], %w[e], %w[q]], BatchTestJobs.writes
          assert_equal [*LOAD_ITEMS, *LOAD_ITEMS, *PUBLISH_ITEMS].sort, names
        end

        def test_a_completed_instance_ends_without_running_the_steps
          run_once(PAIR)
          writes = BatchTestJobs.writes.dup

          assert_equal :completed, run_once(PAIR).status
          assert_equal writes, BatchTestJobs.writes
        end

        def test_again_runs_the_whole_batch_as_a_new_run
          run_once(PAIR)

          assert_equal :completed, run_once(PAIR, again: true).status
          assert_equal [2], instance_runs
          assert_equal (ALL_ITEMS * 2).sort, names
        end

        def test_a_failed_again_run_resumes_from_its_point_when_it_is_retried
          run_once(RETRYING)
          fail_once_on(%w[q])
          record = enqueued(RETRYING, again: true)

          assert_equal :retried, executor.call(record).status
          @clock.advance(1)
          assert_equal :completed, executor.call(claim(RETRYING)).status

          assert_equal [%w[a b], %w[c d], %w[e], %w[p], %w[q]], BatchTestJobs.writes.drop(5)
          assert_equal [2], instance_runs
        end

        def test_another_job_running_the_same_instance_ends_with_a_note
          params = JSON.generate(DAY)
          holder = enqueued(PAIR, params:)
          Instances.new(@pool, clock: @clock).start(holder, identifying: DAY, params:)
          outcome = executor.call(enqueued(PAIR, params:))
          assert_equal :already_running, outcome.status
          assert_includes @output.string, "another job is running this batch"
          assert_equal "running", row(holder.id)["status"]
        end

        def test_params_that_are_not_identifying_do_not_start_a_new_instance
          run_once(PAIR)
          run_once(PAIR, note: "another note")

          assert_equal ["completed"], statuses("boto_job_instances")
          assert_equal 1, instance_runs.size
        end

        def test_a_stop_inside_a_chunk_finishes_it_and_releases_the_job
          stop_after_first_write
          outcome = run_once(PAIR, stop: -> { @stopping })

          assert_equal :released, outcome.status
          assert_equal [%w[a b]], BatchTestJobs.writes
          assert_equal ["queued", 0], row_of(outcome.record)
        end

        def test_the_next_run_after_a_stop_inside_a_chunk_completes_without_repeating
          stop_after_first_write
          run_once(PAIR, stop: -> { @stopping })
          @stopping = false

          assert_equal :completed, run_once(PAIR).status
          assert_equal [%w[a b], %w[c d], %w[e], %w[p], %w[q]], BatchTestJobs.writes
          assert_equal ALL_ITEMS.sort, names
        end

        def test_a_stop_between_steps_leaves_the_next_step_for_the_next_run
          stop_after_write_of(%w[e])
          assert_equal :released, run_once(PAIR, stop: -> { @stopping }).status
          assert_equal [["BatchTestJobs::LoadStep", "completed"]], step_statuses

          assert_equal :completed, run_once(PAIR).status
          assert_equal [%w[a b], %w[c d], %w[e], %w[p], %w[q]], BatchTestJobs.writes
        end

        def test_a_cancel_in_the_middle_leaves_the_job_for_the_next_claim
          BatchTestJobs.hook = lambda do |point, items|
            raise Async::Cancel if point == :after_write && items == %w[c d]
          end
          record = enqueued(PAIR, params: JSON.generate(DAY))
          assert_raises(Async::Cancel) { executor.call(record) }
          assert_equal "running", row(record.id)["status"]

          @queue.release(record)
          BatchTestJobs.hook = ->(_point, _items) {}
          assert_equal :completed, executor.call(claim(PAIR)).status
          assert_equal ALL_ITEMS.sort, names
        end

        def test_a_dead_process_is_resumed_by_the_same_job_after_recovery
          BatchTestJobs.hook = lambda do |point, items|
            raise BatchTestJobs::Died if point == :before_write && items == %w[c d]
          end
          record = enqueued(PAIR, params: JSON.generate(DAY))
          assert_raises(BatchTestJobs::Died) { executor.call(record) }

          @clock.advance(1)
          Queue::Recovery.new(@pool, clock: @clock).recover(stale_after: 0)
          BatchTestJobs.hook = ->(_point, _items) {}
          assert_equal :completed, executor.call(claim(PAIR)).status
          assert_equal ALL_ITEMS.sort, names
        end

        def test_a_lost_owner_writes_nothing_and_reports_lost
          # Taken before the run: a write inside the chunk's transaction would be rolled back with the steal.
          stolen = enqueued(PAIR, params: JSON.generate(DAY))
          @pool.execute("UPDATE boto_jobs SET owner = 'other' WHERE id = #{stolen.id}")

          assert_equal :lost, executor.call(stolen).status
          assert_equal %w[running other], [row(stolen.id)["status"], row(stolen.id)["owner"]]
          assert_empty BatchTestJobs.writes
        end

        def test_retry_on_schedules_a_retry_that_resumes_the_batch
          fail_once_on(%w[q])
          outcome = run_once(RETRYING)
          assert_equal :retried, outcome.status

          @clock.advance(1)
          assert_equal :completed, executor.call(claim(RETRYING)).status
          assert_equal [%w[a b], %w[c d], %w[e], %w[p], %w[q]], BatchTestJobs.writes
          assert_equal ALL_ITEMS.sort, names
        end

        def test_a_failed_tasklet_result_fails_the_job_with_its_code
          BatchTestJobs.hook = ->(_point, _items) { Boto::Operation::Result.failure(:rejected) }
          outcome = run_once(NOTIFYING)

          assert_equal [:failed, "rejected"], [outcome.status, outcome.error.code]
          assert_equal [["BatchTestJobs::NotifyTasklet", "failed"]], step_statuses
        end

        def test_a_raising_tasklet_fails_the_job
          BatchTestJobs.hook = ->(_point, _items) { raise BatchTestJobs::ProbeError }

          assert_equal [:failed, "BatchTestJobs::ProbeError"], run_once(NOTIFYING).then { [it.status, it.error.error_class] }
        end

        def test_a_batch_without_a_batch_runner_fails_with_a_clear_error
          record = enqueued(PAIR, params: JSON.generate(DAY))
          outcome = Executor.new(queue: @queue, registry: Registry.new(BatchTestJobs), output: @output).call(record)

          assert_equal [:failed, "Boto::Jobs::Error"], [outcome.status, outcome.error.error_class]
        end

        private

        def executor(stop: -> { false })
          batches = BatchRunner.new(pool: @pool, clock: @clock, stop:, sleeper: ->(_seconds) {})
          Executor.new(queue: @queue, registry: Registry.new(BatchTestJobs), output: @output, batches:)
        end

        def enqueued(job, params: JSON.generate(DAY), again: false)
          @queue.enqueue(job:, params:, queue: "default", again:)
          claim(job)
        end

        def claim(job) = @queue.claim(queue: "default", limit: 1, jobs: [job]).first

        def run_once(job, again: false, stop: -> { false }, note: nil)
          values = note ? DAY.merge(note:) : DAY
          record = enqueued(job, params: JSON.generate(values), again:)
          executor(stop:).call(record)
        end

        def fail_once_on(items)
          failed = false
          BatchTestJobs.hook = lambda do |point, batch|
            next unless point == :before_write && batch == items && !failed

            failed = true
            raise BatchTestJobs::ProbeError
          end
        end

        def stop_after_first_write
          @stopping = false
          BatchTestJobs.hook = lambda do |point, _items|
            @stopping = true if point == :after_write && BatchTestJobs.writes.size == 1
          end
        end

        def stop_after_write_of(items)
          @stopping = false
          BatchTestJobs.hook = lambda do |point, batch|
            @stopping = true if point == :after_write && batch == items
          end
        end

        def names = @pool.select_column("SELECT name FROM batch_probe").sort

        def statuses(table) = @pool.select_column("SELECT status FROM #{table}")

        def step_statuses
          @pool.select("SELECT name, status FROM boto_job_steps ORDER BY position", [])
        end

        def instance_runs = @pool.select_column("SELECT run FROM boto_job_instances")

        def row_of(record) = [row(record.id)["status"], row(record.id)["attempts"]]
      end

      class BatchExecutorSqliteTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include BatchExecutorTests

        def database_url = JobsTestHelper::SQLITE_MEMORY_URL
      end

      class BatchExecutorPostgresTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include BatchExecutorTests

        def database_url = postgres_url_or_skip
      end
    end
  end
end
