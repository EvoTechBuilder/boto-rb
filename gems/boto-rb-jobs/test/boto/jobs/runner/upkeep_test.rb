# frozen_string_literal: true

require "test_helper"
require "delegate"
require_relative "../../../support/runner_harness"

# The upkeep of the loop: recover and prune run on their own intervals, first on the first turn, and a failing sweep
# is logged without stopping the others.
class RunnerSweepsTest < Minitest::Test
  def setup
    @now = 0
    @sweeps = Boto::Jobs::Runner::Sweeps.new(clock: -> { @now }, every: { recover: 60, prune: 3600 })
  end

  def test_every_sweep_is_due_on_the_first_call
    assert_equal %i[recover prune], @sweeps.due
  end

  def test_a_sweep_waits_for_its_interval
    @sweeps.due
    @now = 59

    assert_empty @sweeps.due
  end

  def test_each_sweep_comes_back_after_its_own_interval
    @sweeps.due
    @now = 60

    assert_equal [:recover], @sweeps.due
    @now = 3600

    assert_equal %i[recover prune], @sweeps.due
  end
end

module RunnerUpkeepTests
  # Records each sweep; fails the recovery on demand.
  class RecordingRecovery
    attr_reader :calls
    attr_accessor :failing

    def initialize
      @calls = Hash.new(0)
    end

    def recover(**)
      @calls[:recover] += 1
      raise StandardError, "recovery down" if failing

      nil
    end

    def prune(**) = @calls[:prune] += 1
  end

  def test_recover_and_prune_run_on_the_first_turn
    recovery = RecordingRecovery.new
    runner = build_runner(recovery:)

    scenario { running(runner) { wait_for { recovery.calls[:prune].positive? } } }

    assert_operator recovery.calls[:recover], :>=, 1
    assert_equal 1, recovery.calls[:prune]
  end

  def test_the_sweeps_come_back_on_their_intervals
    recovery = RecordingRecovery.new
    clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
    sweeps = Boto::Jobs::Runner::Sweeps.new(clock:, every: { recover: 0.05, prune: 0.2 })
    runner = build_runner(recovery:, sweeps:)

    scenario do
      running(runner) { sleep 0.3 }
    end

    assert_operator recovery.calls[:recover], :>=, 3
    assert_includes 2..3, recovery.calls[:prune]
  end

  def test_a_failing_sweep_is_logged_and_the_others_still_run
    recovery = RecordingRecovery.new
    recovery.failing = true
    runner = build_runner(recovery:)

    scenario do
      running(runner) { wait_for { recovery.calls[:prune].positive? } }
    end

    assert_equal 1, @output.string.scan("recover failed: StandardError").size
  end
end

class RunnerUpkeepSqliteTest < Minitest::Test
  include RunnerHarness
  include SqliteFile
  include RunnerUpkeepTests
end

class RunnerUpkeepPostgresTest < Minitest::Test
  include RunnerHarness
  include RunnerUpkeepTests

  def database_url = postgres_url_or_skip
end
