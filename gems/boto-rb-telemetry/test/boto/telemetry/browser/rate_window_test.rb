# frozen_string_literal: true

require "test_helper"

class RateWindowTest < Minitest::Test
  RateWindow = Boto::Telemetry::Browser::RateWindow

  class Clock
    attr_accessor :now

    def initialize(now) = @now = now

    def call = @now
  end

  def setup
    @clock = Clock.new(120.0)
    @window = RateWindow.new(limit: 2, period: 60, max_keys: 3, clock: @clock)
  end

  def test_admits_up_to_the_limit_and_refuses_the_next
    @window.check!("1.2.3.4")
    @window.check!("1.2.3.4")

    error = assert_raises(Boto::Error::TooManyRequests) { @window.check!("1.2.3.4") }
    assert_equal 60, error.retry_after
  end

  def test_keys_do_not_share_the_count
    2.times { @window.check!("1.2.3.4") }

    assert_nil @window.check!("5.6.7.8")
  end

  def test_a_new_window_starts_the_count_again
    2.times { @window.check!("1.2.3.4") }
    @clock.now = 180.0

    assert_nil @window.check!("1.2.3.4")
  end

  def test_reset_in_is_the_seconds_left_in_the_window
    @clock.now = 150.2
    2.times { @window.check!("a") }

    error = assert_raises(Boto::Error::TooManyRequests) { @window.check!("a") }
    assert_equal 30, error.retry_after
  end

  def test_the_oldest_key_is_evicted_past_max_keys
    %w[a b c].each { |key| @window.check!(key) }
    @window.check!("d")
    @window.check!("a")

    assert_nil @window.check!("a") # "a" was evicted, so it starts again at 1
  end
end
