# frozen_string_literal: true

require "test_helper"
require "delegate"
require_relative "../../../support/runner_harness"

# A cycle that fails: the loop logs one line per change of error class and keeps going with the rest.
module RunnerFailuresTests
  class OutageError < StandardError; end

  # A queue that fails on demand, in claim (the database is down) or in complete (the end write fails).
  class FlakyQueue < SimpleDelegator
    attr_accessor :down, :only_queue, :fail_writes

    def claim(queue:, **)
      raise OutageError if down && (only_queue.nil? || only_queue == queue)

      __getobj__.claim(queue:, **)
    end

    def complete(record)
      raise OutageError if fail_writes

      __getobj__.complete(record)
    end
  end

  # A scheduler whose start fails the first time, so the test can see the start retried on the next cycle.
  class FlakyScheduler
    attr_reader :starts, :ticks

    def initialize
      @starts = 0
      @ticks = 0
    end

    def start
      @starts += 1
      raise OutageError if @starts == 1
    end

    def tick = @ticks += 1
  end

  def test_an_outage_writes_one_line_and_one_more_when_it_ends
    queue = FlakyQueue.new(@queue)
    queue.down = true
    runner = build_runner(queue:)

    scenario do
      running(runner) do
        sleep 0.1
        queue.down = false
        id = enqueue
        wait_for { row(id)["status"] == "completed" }
      end
    end

    assert_equal 1, @output.string.scan("claim default failed: #{OutageError}").size
    assert_includes @output.string, "claim default recovered"
  end

  def test_a_failing_queue_does_not_stop_the_others
    queue = FlakyQueue.new(@queue)
    queue.down = true
    queue.only_queue = "default"
    id = enqueue("Quick", queue: "batch")
    runner = build_runner(queue:, queues: { default: 1, batch: 1 })

    scenario do
      running(runner) { wait_for { row(id)["status"] == "completed" } }
    end
  end

  def test_a_failing_scheduler_is_started_again_and_does_not_stop_the_claims
    scheduler = FlakyScheduler.new
    id = enqueue
    runner = build_runner(scheduler:)

    scenario do
      running(runner) { wait_for { row(id)["status"] == "completed" && scheduler.ticks.positive? } }
    end

    assert_equal 2, scheduler.starts
    assert_equal 1, @output.string.scan("scheduler failed: #{OutageError}").size
  end

  def test_a_failed_end_write_is_logged_and_the_job_is_left_for_recovery
    queue = FlakyQueue.new(@queue)
    queue.fail_writes = true
    id = enqueue
    runner = build_runner(queue:)

    scenario do
      running(runner) do
        wait_for { runner.idle? && @output.string.include?("error: #{OutageError}") }
      end
    end

    assert_equal "running", row(id)["status"]
  end
end

class RunnerFailuresSqliteTest < Minitest::Test
  include RunnerHarness
  include SqliteFile
  include RunnerFailuresTests
end

class RunnerFailuresPostgresTest < Minitest::Test
  include RunnerHarness
  include RunnerFailuresTests

  def database_url = postgres_url_or_skip
end
