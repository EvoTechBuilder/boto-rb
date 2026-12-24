# frozen_string_literal: true

require "test_helper"
require "delegate"
require "stringio"
require_relative "../../support/runner_harness"

# The beat thread on its own: a fake queue that keeps some records, and the runner's beat during a busy job.
class HeartbeatTest < Minitest::Test
  BEAT = 0.01
  NEVER = 30
  QUIET = 0.05

  # Keeps only the records in `keep`, and remembers each beat it got.
  class FakeQueue
    attr_reader :beats

    def initialize(keep:, fail: false)
      @keep = keep
      @fail = fail
      @beats = []
    end

    def heartbeat(records)
      @beats << records
      raise StandardError, "database is down" if @fail

      records.select { @keep.include?(it) }
    end
  end

  def setup
    @output = StringIO.new
    @wakeups = Thread::Queue.new
    @threads = Thread.list.size
  end

  def test_beats_the_held_records_on_each_interval
    queue = FakeQueue.new(keep: [:a])
    beat(queue, records: -> { [:a] }, interval: BEAT).tap { sleep QUIET }.stop(join: 1)

    assert_operator queue.beats.size, :>=, 2
    assert_empty @wakeups
  end

  def test_a_record_not_held_is_reported_as_lost
    queue = FakeQueue.new(keep: [:a])
    beat(queue, records: -> { %i[a b] }, interval: BEAT).tap { sleep QUIET }.stop(join: 1)

    assert_equal [Boto::Jobs::Heartbeat::LOST, [:b]], @wakeups.pop(timeout: 1)
  end

  def test_no_query_while_no_job_is_held
    queue = FakeQueue.new(keep: [])
    beat(queue, records: -> { [] }, interval: BEAT).tap { sleep QUIET }.stop(join: 1)

    assert_empty queue.beats
  end

  def test_an_error_is_logged_by_class_and_the_beat_goes_on
    queue = FakeQueue.new(keep: [:a], fail: true)
    beat(queue, records: -> { [:a] }, interval: BEAT).tap { sleep QUIET }.stop(join: 1)

    assert_operator queue.beats.size, :>=, 2
    assert_includes @output.string, "heartbeat failed: StandardError"
    refute_includes @output.string, "database is down"
  end

  def test_stop_ends_the_thread_without_waiting_for_the_interval
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    beat(FakeQueue.new(keep: []), records: -> { [] }, interval: NEVER).stop(join: 1)

    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 1
    assert_equal @threads, Thread.list.size
  end

  private

  def beat(queue, records:, interval:)
    Boto::Jobs::Heartbeat.new(queue:, records:, wakeups: @wakeups, interval:, output: @output).start
  end
end

# A busy job holds the reactor with no IO: the beat must still reach the database, from its own thread.
module RunnerHeartbeatTests
  BUSY_LIMIT = 3

  # Counts the beats that reach the queue; the rest goes to the real one.
  class CountingQueue < SimpleDelegator
    attr_reader :beats

    def initialize(queue)
      super
      @beats = 0
    end

    def heartbeat(records)
      @beats += 1 unless records.empty?
      __getobj__.heartbeat(records)
    end
  end

  def test_a_job_that_holds_the_reactor_still_gets_beats
    queue = CountingQueue.new(@queue)
    RunnerTestJobs.hook = ->(_name) { busy_until(BUSY_LIMIT) { queue.beats.positive? } }
    id = enqueue
    runner = build_runner(queue:, heartbeat_every: 0.05)

    scenario do
      running(runner) { wait_for { row(id)["status"] == "completed" } }
    end

    assert_operator queue.beats, :>=, 1
  end

  def test_no_beat_is_sent_without_jobs
    queue = CountingQueue.new(@queue)
    runner = build_runner(queue:, heartbeat_every: 0.01)

    scenario do
      running(runner) { sleep 0.1 }
    end

    assert_equal 0, queue.beats
  end

  private

  # Computes without IO, so the reactor never turns, until the block is true or the limit passes.
  def busy_until(limit)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + limit
    nil until yield || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
  end
end

class RunnerHeartbeatSqliteTest < Minitest::Test
  include RunnerHarness
  include SqliteFile
  include RunnerHeartbeatTests
end

class RunnerHeartbeatPostgresTest < Minitest::Test
  include RunnerHarness
  include RunnerHeartbeatTests

  def database_url = postgres_url_or_skip
end
