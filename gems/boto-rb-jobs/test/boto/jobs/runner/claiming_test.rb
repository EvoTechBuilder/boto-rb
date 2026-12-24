# frozen_string_literal: true

require "test_helper"
require "delegate"
require_relative "../../../support/runner_harness"

# What the loop claims and when: each queue keeps its own slots, a job's end wakes the loop, a retry waits its time.
module RunnerClaimingTests
  def test_each_queue_keeps_its_own_slots
    RunnerTestJobs.hook = ->(name) { wait_for { @released } if name == :batch }
    batch_ids = Array.new(2) { enqueue("Batch", queue: "batch") }
    quick_ids = Array.new(3) { enqueue }
    runner = build_runner(queues: { default: 2, batch: 1 })

    scenario do
      running(runner) do
        wait_for { quick_ids.all? { row(it)["status"] == "completed" } }
        assert_equal %w[running queued], batch_ids.map { row(it)["status"] }
      end
    end
  end

  def test_a_job_end_wakes_the_loop_so_a_full_queue_turns_over_fast
    ids = Array.new(50) { enqueue }
    runner = build_runner(queues: { default: 5 }, poll: 1)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    scenario(deadline: 8) do
      running(runner) { wait_for { ids.all? { row(it)["status"] == "completed" } } }
    end

    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 5
  end

  def test_a_retry_runs_only_after_its_wait
    attempts = 0
    RunnerTestJobs.hook = lambda do |_name|
      attempts += 1
      raise RunnerTestJobs::TestError if attempts == 1
    end
    id = enqueue("Retrying")
    runner = build_runner

    scenario do
      running(runner) do
        wait_for { attempts == 1 && row(id)["status"] == "queued" }
        assert_operator row(id)["run_at"], :>, Boto::Jobs::DatabaseClock.new(@pool).now
        @pool.execute("UPDATE boto_jobs SET run_at = 0 WHERE id = #{@pool.dialect.placeholder(1)}", [id])
        wait_for { row(id)["status"] == "completed" }
      end
    end

    assert_equal 2, attempts
    assert_equal 2, row(id)["attempts"]
  end

  def test_a_full_queue_is_not_queried
    RunnerTestJobs.hook = ->(_name) { wait_for { @released } }
    3.times { enqueue }
    queue = CountingQueue.new(@queue)
    runner = build_runner(queue:, queues: { default: 1 })

    scenario do
      running(runner) do
        wait_for { runner.running.size == 1 }
        sleep 0.1
        assert_equal 1, queue.claims
      end
    end
  end

  def test_a_job_starts_with_empty_fiber_storage
    seen = []
    RunnerTestJobs.hook = lambda do |_name|
      seen << [Fiber[:outer], Fiber[:inner]]
      Fiber[:inner] = :set
    end
    2.times { enqueue }
    runner = build_runner(queues: { default: 1 })

    scenario do
      Fiber[:outer] = :set
      running(runner) { wait_for { seen.size == 2 } }
    end

    assert_equal [[nil, nil], [nil, nil]], seen
  end

  def test_idle_and_running_follow_the_jobs
    RunnerTestJobs.hook = ->(_name) { wait_for { @released } }
    id = enqueue
    runner = build_runner

    scenario do
      running(runner) do
        wait_for { !runner.running.empty? }
        refute_predicate runner, :idle?
        assert_equal [id], runner.running.map(&:id)
      end
    end

    assert_predicate runner, :idle?
  end

  # Counts the claims that reach the queue; everything else goes to the real one.
  class CountingQueue < SimpleDelegator
    attr_reader :claims

    def initialize(queue)
      super
      @claims = 0
    end

    def claim(**)
      @claims += 1
      __getobj__.claim(**)
    end
  end
end

class RunnerClaimingSqliteTest < Minitest::Test
  include RunnerHarness
  include SqliteFile
  include RunnerClaimingTests
end

class RunnerClaimingPostgresTest < Minitest::Test
  include RunnerHarness
  include RunnerClaimingTests

  def database_url = postgres_url_or_skip
end
