# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/queue_fixtures"
require_relative "../../../support/batch_fixtures"
require_relative "../../../support/chunk_fixtures"

module Boto
  module Jobs
    module Batch
      # What the chunks leave in a real table, with a unique index that refuses a second copy of an item. Shared by the
      # SQLite and PostgreSQL classes.
      module ChunkRunnerTests
        include ChunkFixtures

        ITEMS = %w[a b c d e].freeze
        CHUNK = 2
        STEP = "load"

        # Stands in for the steps: the process dies at its save point, before the save reaches the database.
        class CrashingSteps
          def initialize(steps, plan)
            @steps = steps
            @plan = plan
          end

          def save(step, record, **)
            @plan.hit(:before_save)
            @steps.save(step, record, **)
          end
        end

        def setup
          super
          @pool.execute("CREATE TABLE chunk_probe (name TEXT NOT NULL)")
          @pool.execute("CREATE UNIQUE INDEX chunk_probe_name ON chunk_probe (name)")
          @record = batch_record
          @instance = start_instance(@record).instance
          @committed = []
        end

        def teardown
          @pool.execute("DROP TABLE IF EXISTS chunk_probe")
          super
        end

        def names = @pool.select_column("SELECT name FROM chunk_probe ORDER BY name")

        def fresh_step = steps.start(@instance, @record, name: STEP, position: 1)

        def current_step = steps.find(@instance, STEP)

        def current_class(**) = ChunkFixtures.step_class(chunk: CHUNK, **)

        # Each item goes into the table. The after_commit is registered before the item can fail, so a rolled back item
        # must leave its hook behind too.
        def store(fail_on: [], transient: nil)
          lambda do |chunk|
            chunk.each do |name|
              @pool.after_commit { @committed << name }
              raise transient || ProbeError.new(name) if fail_on.include?(name)

              JobDatabases.insert(@pool, :chunk_probe, { name: })
            end
          end
        end

        def run_chunks(step, plan: NO_CRASH, stop: -> { false })
          params = ChunkFixtures.params(items: ITEMS, store: store, plan:)
          runner_steps = plan.equal?(NO_CRASH) ? steps : CrashingSteps.new(steps, plan)
          ChunkRunner.new(pool: @pool, steps: runner_steps, record: @record, params:, stop:).call(current_class, step)
        end

        # Dies at `point`, then runs again from what the database holds, and checks that every item is there once.
        def assert_resumes_after_crash(point, nth: 1)
          plan = CrashPlan.new(point, nth:)
          stop = -> { plan.hit(:after_commit) && false }
          assert_raises(Crash) { run_chunks(fresh_step, plan:, stop:) }

          run_chunks(current_step)

          assert_equal ITEMS, names
          assert_equal [ITEMS.size, ITEMS.size], [current_step.read_count, current_step.written_count]
        end

        def test_a_crash_before_the_first_read_repeats_nothing
          assert_resumes_after_crash(:read)
        end

        def test_a_crash_in_the_middle_of_a_read_repeats_nothing
          assert_resumes_after_crash(:read, nth: 3)
        end

        def test_a_crash_in_processing_repeats_nothing
          assert_resumes_after_crash(:process, nth: 2)
        end

        def test_a_crash_before_the_write_repeats_nothing
          assert_resumes_after_crash(:before_write)
        end

        def test_a_crash_after_the_write_repeats_nothing
          assert_resumes_after_crash(:after_write)
        end

        def test_a_crash_before_the_save_repeats_nothing
          assert_resumes_after_crash(:before_save, nth: 2)
        end

        def test_a_crash_right_after_the_commit_repeats_nothing
          assert_resumes_after_crash(:after_commit, nth: 2)
        end

        def test_a_write_retry_rewrites_the_chunk_once_and_sleeps_outside_the_transaction
          attempts = 0
          calls = Hash.new(0)
          in_transaction = []
          flaky = lambda do |chunk|
            attempts += 1
            raise TransientError, "busy" if attempts < 3

            chunk.each { JobDatabases.insert(@pool, :chunk_probe, { name: it }) }
          end
          step_class = ChunkFixtures.step_class(chunk: CHUNK) { retry_on TransientError, attempts: 3, wait: 0 }
          sleeper = ->(_seconds) { in_transaction << !@pool.current_hold.nil? }
          transform = lambda do |item|
            calls[item] += 1
            item
          end
          params = ChunkFixtures.params(items: ITEMS, store: flaky, transform:)
          ChunkRunner.new(pool: @pool, steps: steps, record: @record, params:, sleeper:).call(step_class, fresh_step)

          assert_equal ITEMS, names
          assert_equal ITEMS.to_h { [it, 1] }, calls
          assert_equal [false, false], in_transaction
        end

        def test_a_bad_item_in_five_is_isolated_and_the_rest_commit_with_the_checkpoint
          step_class = ChunkFixtures.step_class(chunk: 5) { skip_on ProbeError, limit: 5 }
          params = ChunkFixtures.params(items: ITEMS, store: store(fail_on: %w[c]))
          ChunkRunner.new(pool: @pool, steps: steps, record: @record, params:).call(step_class, fresh_step)

          assert_equal %w[a b d e], names
          assert_equal %w[a b d e], @committed
          assert_equal [5, 4, 1], [current_step.read_count, current_step.written_count, current_step.skipped_count]
          assert_equal({ "at" => 5 }, current_step.checkpoint)
        end

        def test_a_transient_failure_that_runs_out_is_isolated_when_skip_covers_it
          step_class = ChunkFixtures.step_class(chunk: CHUNK) do
            retry_on TransientError, attempts: 2, wait: 0
            skip_on TransientError, limit: 5
          end
          busy = store(fail_on: %w[b], transient: TransientError.new("busy"))
          params = ChunkFixtures.params(items: ITEMS, store: busy)
          ChunkRunner.new(pool: @pool, steps: steps, record: @record, params:).call(step_class, fresh_step)

          assert_equal %w[a c d e], names
          assert_equal 1, current_step.skipped_count
        end

        def test_an_ownership_loss_during_the_write_undoes_the_chunk
          other_owner = @record.with(owner: "someone-else")
          params = ChunkFixtures.params(items: ITEMS, store: store)
          assert_raises(OwnershipLost) do
            ChunkRunner.new(pool: @pool, steps: steps, record: other_owner, params:).call(current_class, fresh_step)
          end

          assert_empty names
          assert_empty @committed
        end

        # publish and storage writes are refused under the mark, so an after_commit hook must run without it.
        def test_an_after_commit_hook_runs_outside_the_write_mark
          marks = []
          store = lambda do |chunk|
            chunk.each do |name|
              @pool.after_commit { marks << Fiber[Boto::Concurrency::TRANSACTION_KEY] }
              JobDatabases.insert(@pool, :chunk_probe, { name: })
            end
          end
          params = ChunkFixtures.params(items: %w[a], store:)
          ChunkRunner.new(pool: @pool, steps: steps, record: @record, params:).call(current_class, fresh_step)

          assert_equal [nil], marks
        end

        # The data is already in the database when the hook fails: a retry or a skip would write the chunk twice.
        def test_a_failing_after_commit_hook_never_writes_the_chunk_again
          step_class = ChunkFixtures.step_class(chunk: CHUNK) do
            retry_on TransientError, attempts: 3, wait: 0
            skip_on TransientError, limit: 5
          end
          store = lambda do |chunk|
            @pool.after_commit { raise TransientError, "mail is down" }
            chunk.each { |name| @pool.execute("INSERT INTO chunk_probe (name) VALUES ('#{name}-#{chunk.size}')") }
          end
          params = ChunkFixtures.params(items: %w[a b], store:)

          assert_raises(TransientError) do
            ChunkRunner.new(pool: @pool, steps: steps, record: @record, params:).call(step_class, fresh_step)
          end
          assert_equal %w[a-2 b-2], names
          assert_equal [2, 0], [current_step.written_count, current_step.retry_count]
        end

        def test_a_stop_between_chunks_leaves_the_rest_for_the_next_run
          result = run_chunks(fresh_step, stop: -> { true })

          assert_equal :stopped, result.status
          assert_equal %w[a b], names
          assert_equal({ "at" => 2 }, result.step.checkpoint)
        end
      end

      class ChunkRunnerSqliteTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include BatchFixtures
        include ChunkRunnerTests

        def database_url = JobsTestHelper::SQLITE_MEMORY_URL
      end

      class ChunkRunnerPostgresTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include BatchFixtures
        include ChunkRunnerTests

        def database_url = postgres_url_or_skip
      end
    end
  end
end
