# frozen_string_literal: true

require "test_helper"
require "stringio"

class Boto::CLI::ReactorMonitorTest < Minitest::Test
  INTERVAL = 0.05
  THRESHOLD = 0.1
  NEVER_SLEEP = ->(_seconds) {}
  NOW = -> { 0.0 }

  def test_tick_without_lag_writes_nothing
    err = StringIO.new
    monitor = monitor_with_clock([INTERVAL], err: err)

    monitor.check(0.0)

    assert_empty err.string
  end

  def test_tick_with_lag_above_the_threshold_writes_its_duration
    err = StringIO.new
    monitor = monitor_with_clock([0.35], err: err)

    monitor.check(0.0)

    assert_equal 1, err.string.lines.size
    assert_includes err.string, "the reactor was blocked for 300 ms"
  end

  def test_lag_within_the_threshold_writes_nothing
    err = StringIO.new
    monitor = monitor_with_clock([INTERVAL + (THRESHOLD / 2)], err: err)

    monitor.check(0.0)

    assert_empty err.string
  end

  def test_run_checks_each_tick_until_stop
    err = StringIO.new
    ticks = 0
    monitor = nil
    sleeper = lambda do |_seconds|
      ticks += 1
      monitor.stop if ticks == 2
    end
    monitor = Boto::CLI::Server::ReactorMonitor.new(err: err, interval: INTERVAL, clock: NOW, sleeper: sleeper)

    monitor.run

    assert_equal 2, ticks
    assert_empty err.string
  end

  def test_run_sleeps_the_interval
    slept = []
    monitor = nil
    sleeper = lambda do |seconds|
      slept << seconds
      monitor.stop
    end
    monitor = Boto::CLI::Server::ReactorMonitor.new(err: StringIO.new, interval: INTERVAL, clock: NOW, sleeper: sleeper)

    monitor.run

    assert_equal [INTERVAL], slept
  end

  private

  def monitor_with_clock(values, err:)
    clock = -> { values.shift }
    Boto::CLI::Server::ReactorMonitor.new(err: err, interval: INTERVAL, threshold: THRESHOLD,
                                          clock: clock, sleeper: NEVER_SLEEP)
  end
end
