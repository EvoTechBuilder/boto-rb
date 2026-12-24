# frozen_string_literal: true

require "test_helper"
require "delegate"
require_relative "../../../support/runner_harness"

# The stop: the jobs in progress get the timeout to finish, the rest are interrupted and given back, and none is lost.
module RunnerStoppingTests
  def test_stop_waits_for_a_job_that_finishes_in_time
    RunnerTestJobs.hook = ->(_name) { sleep 0.1 }
    id = enqueue
    runner = build_runner

    scenario do
      running(runner) do
        wait_for { !runner.idle? }
        runner.stop(timeout: RunnerHarness::STOP_TIMEOUT)
        assert_equal "completed", row(id)["status"]
        assert_predicate runner, :idle?
      end
    end
  end

  def test_a_job_past_the_deadline_goes_back_to_the_queue_with_its_attempt
    RunnerTestJobs.hook = ->(_name) { wait_for { @released } }
    id = enqueue
    runner = build_runner

    scenario do
      running(runner) do
        wait_for { !runner.idle? }
        runner.stop(timeout: 0.1)
      end
    end

    assert_equal "queued", row(id)["status"]
    assert_equal 0, row(id)["attempts"]
    assert_includes @output.string, "#{id} interrupted by the stop: back to the queue"
  end

  def test_a_job_that_ignores_the_interruption_does_not_hold_the_stop
    stubborn_until = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 1.5
    RunnerTestJobs.hook = ->(_name) { keep_running_until(stubborn_until) }
    id = enqueue
    runner = build_runner
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    scenario do
      running(runner) do
        wait_for { !runner.idle? }
        runner.stop(timeout: 0.1)
        assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 1.5
        assert_equal "running", row(id)["status"]
      end
    end
  end

  def test_stop_before_run_and_twice_are_harmless
    runner = build_runner

    scenario do
      runner.stop(timeout: RunnerHarness::STOP_TIMEOUT)
      runner.stop(timeout: RunnerHarness::STOP_TIMEOUT)
      runner.run
    end

    assert_predicate runner, :stopping?
    assert_predicate runner, :idle?
  end

  def test_stop_twice_while_the_loop_runs
    runner = build_runner

    scenario do
      running(runner) do
        sleep 0.05
        runner.stop(timeout: RunnerHarness::STOP_TIMEOUT)
        runner.stop(timeout: RunnerHarness::STOP_TIMEOUT)
      end
    end

    assert_predicate runner, :stopping?
  end

  def test_a_second_stop_cuts_the_wait_of_the_first
    RunnerTestJobs.hook = ->(_name) { wait_for { @released } }
    id = enqueue
    runner = build_runner

    scenario(deadline: 3) do |task|
      running(runner) do
        wait_for { !runner.idle? }
        first = task.async { runner.stop(timeout: 60) }
        runner.stop(timeout: 0)
        first.wait
      end
    end

    assert_equal "queued", row(id)["status"]
  end

  def test_a_lost_job_is_interrupted_and_nothing_is_written
    RunnerTestJobs.hook = lambda do |_name|
      @pool.execute("UPDATE boto_jobs SET owner = 'thief' WHERE owner IS NOT NULL", [])
      wait_for { @released }
    end
    id = enqueue
    runner = build_runner(heartbeat_every: 0.05)

    scenario do
      running(runner) do
        wait_for { runner.idle? && row(id)["owner"] == "thief" }
      end
    end

    assert_equal %w[running thief], row(id).values_at("status", "owner")
  end

  # The queue hands the job over after the stop has begun, as a slow database does.
  def test_a_job_claimed_while_the_stop_begins_goes_back_to_the_queue
    ran = false
    RunnerTestJobs.hook = ->(_name) { ran = true }
    id = enqueue
    runner = build_runner(queue: SlowClaim.new(@queue), executor: Boto::Jobs::Executor.new(
      queue: @queue, registry: Boto::Jobs::Registry.new(RunnerTestJobs), output: @output
    ))

    scenario do
      running(runner) do
        wait_for { row(id)["status"] == "running" }
        runner.stop(timeout: RunnerHarness::STOP_TIMEOUT)
        assert_equal ["queued", 0], row(id).values_at("status", "attempts")
      end
    end
    refute ran
  end

  # Holds the claimed jobs for a moment before the loop gets them.
  class SlowClaim < SimpleDelegator
    def claim(**) = super.tap { |records| sleep 0.1 unless records.empty? }
  end

  def test_no_thread_is_left_after_stop
    threads = Thread.list.size
    id = enqueue
    runner = build_runner(heartbeat_every: 0.05)
    scenario do
      running(runner) { wait_for { row(id)["status"] == "completed" } }
    end

    assert_equal threads, Thread.list.size
  end

  private

  def keep_running_until(deadline)
    until Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      begin
        sleep 0.05
      rescue Exception # rubocop:disable Lint/RescueException
        nil # the job ignores the interruption, on purpose
      end
    end
  end
end

class RunnerStoppingSqliteTest < Minitest::Test
  include RunnerHarness
  include SqliteFile
  include RunnerStoppingTests
end

class RunnerStoppingPostgresTest < Minitest::Test
  include RunnerHarness
  include RunnerStoppingTests

  def database_url = postgres_url_or_skip
end
