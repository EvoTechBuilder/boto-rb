# frozen_string_literal: true

require "test_helper"
require "async"

class Boto::CLI::ServerBackgroundTest < Minitest::Test
  # Stands in for BackgroundJobs: runs until it is stopped, and records how it was stopped.
  class FakeBackground
    STOP_TIME = 0.05
    POLL = 0.01

    attr_reader :events, :timeouts, :interrupted

    def initialize
      @events = []
      @timeouts = []
      @stopped = false
    end

    def run
      @events << :run
      sleep POLL until @stopped
      @events << :run_end
    end

    def stop(timeout:, interrupted: nil)
      @timeouts << timeout
      @interrupted = interrupted
      @events << :stop_begin
      sleep STOP_TIME
      @stopped = true
      @events << :stop_end
    end
  end

  def test_drain_stops_the_background_with_its_timeout_and_waits_for_it
    background = FakeBackground.new
    server = Boto::CLI::Server.new({}, background:)
    drained = nil

    server.run { drained = server.drain(delay: 0, timeout: 2) }

    assert drained
    assert_equal [2], background.timeouts
    assert_equal %i[run stop_begin stop_end run_end], background.events
  end

  def test_drain_hands_the_interruption_to_the_background
    background = FakeBackground.new
    server = Boto::CLI::Server.new({}, background:)
    second_signal = -> { true }

    server.run { server.drain(delay: 0, timeout: 2, interrupted: second_signal) }

    assert_same second_signal, background.interrupted
  end

  def test_without_background_the_drain_is_the_same_as_before
    server = Boto::CLI::Server.new({})

    drained = nil
    server.run { drained = server.drain(delay: 0, timeout: 2) }

    assert drained
  end
end
