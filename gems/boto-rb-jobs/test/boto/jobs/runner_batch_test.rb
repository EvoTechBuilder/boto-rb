# frozen_string_literal: true

require "test_helper"
require "json"
require_relative "../../support/runner_harness"
require_relative "../../support/batch_test_jobs"

module Boto
  module Jobs
    # A batch job through the Runner, which builds its own BatchRunner on the database clock. The stop comes while a
    # chunk is written: the chunk ends, the job goes back to the queue, and the next Runner completes it.
    module RunnerBatchTests
      include RunnerHarness

      PAIR = "BatchTestJobs::Pair"
      DAY = { day: "2026-12-24" }.freeze
      PAUSE = 0.05

      def setup
        super
        BatchTestJobs.reset
        BatchTestJobs.pool = @pool
        @pool.execute("CREATE TABLE batch_probe (name TEXT NOT NULL)")
      end

      def teardown
        @pool&.execute("DROP TABLE IF EXISTS batch_probe")
        super
      end

      def test_a_batch_job_runs_to_completion_through_the_runner
        id = enqueue_pair

        scenario { running(build_batch_runner) { wait_for { row(id)["status"] == "completed" } } }

        assert_equal (BatchTestJobs::LOAD_ITEMS + BatchTestJobs::PUBLISH_ITEMS).sort, names
      end

      def test_a_stop_during_a_chunk_returns_the_job_and_the_next_runner_completes_it
        id = enqueue_pair
        BatchTestJobs.hook = ->(point, items) { sleep(PAUSE) if point == :after_write && items == %w[a b] }

        scenario { running(build_batch_runner) { wait_for { BatchTestJobs.writes.any? } } }
        assert_equal ["queued", 0], [row(id)["status"], row(id)["attempts"]]

        scenario { running(build_batch_runner) { wait_for { row(id)["status"] == "completed" } } }
        assert_equal [%w[a b], %w[c d], %w[e], %w[p], %w[q]], BatchTestJobs.writes
      end

      private

      def build_batch_runner
        Runner.new(pool: @pool, queue: @queue, registry: Registry.new(BatchTestJobs), queues: { default: 5 },
                   output: @output, poll: POLL)
      end

      def enqueue_pair = @queue.enqueue(job: PAIR, params: JSON.generate(DAY), queue: "default")

      def names = @pool.select_column("SELECT name FROM batch_probe").sort
    end

    class RunnerBatchSqliteTest < Minitest::Test
      include RunnerBatchTests

      def database_url = JobsTestHelper::SQLITE_MEMORY_URL
    end

    class RunnerBatchPostgresTest < Minitest::Test
      include RunnerBatchTests

      def database_url = postgres_url_or_skip
    end
  end
end
