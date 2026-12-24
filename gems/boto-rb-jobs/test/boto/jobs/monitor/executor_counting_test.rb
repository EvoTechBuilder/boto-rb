# frozen_string_literal: true

require "test_helper"
require "stringio"

# The executor hands each outcome to the monitor, so a run that completes and a run that fails are both counted.
class ExecutorCountingTest < Minitest::Test
  module CountedJobs
    class Good < Boto::Job
      def perform(**) = nil
    end

    class Broken < Boto::Job
      def perform(**) = raise(ArgumentError, "boom")
    end
  end

  Record = Data.define(:id, :job, :queue, :params, :attempts, :owner)

  # Answers each write as a success: the counting is what this test is about.
  class AcceptingQueue
    def complete(record) = record
    def fail(record, error:) = error && record
  end

  class NoMask
    def filtered?(_name) = false
  end

  def record(job) = Record.new(id: 1, job:, queue: "default", params: "{}", attempts: 1, owner: "x")

  def monitor
    Boto::Jobs::Monitor.new.tap { it.watch(interval: 1, mask: NoMask.new) }
  end

  def executor(monitor)
    Boto::Jobs::Executor.new(queue: AcceptingQueue.new, registry: Boto::Jobs::Registry.new(CountedJobs),
                             output: StringIO.new, monitor:)
  end

  def test_a_completed_and_a_failed_run_are_counted_by_job
    counted = monitor
    counted.activate
    executor = executor(counted)

    executor.call(record("ExecutorCountingTest::CountedJobs::Good"))
    executor.call(record("ExecutorCountingTest::CountedJobs::Broken"))

    rows = counted.drain[:counts].to_h { [it[:job].split("::").last, it] }

    assert_equal [1, 0], [rows["Good"][:completed], rows["Good"][:failed]]
    assert_equal 1, rows["Broken"][:failed]
  end

  def test_without_telemetry_the_executor_counts_nothing
    unwatched = Boto::Jobs::Monitor.new
    unwatched.activate

    executor(unwatched).call(record("ExecutorCountingTest::CountedJobs::Good"))

    assert_empty unwatched.drain[:counts]
  end
end
