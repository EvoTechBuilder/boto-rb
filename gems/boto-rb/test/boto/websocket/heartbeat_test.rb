# frozen_string_literal: true

require "test_helper"
require "async"

class WebSocketHeartbeatTest < Minitest::Test
  EVERY = 0.01
  # Long enough for a few beats of EVERY, short enough to keep the suite fast.
  WAIT = 0.1

  # Counts the heartbeats it gets; closes after `closes_after` of them, as a deadline or a failed write would.
  class FakeSocket
    attr_reader :beats

    def initialize(closes_after: nil)
      @beats = 0
      @closes_after = closes_after
    end

    def heartbeat = @beats += 1

    def closed? = !@closes_after.nil? && @beats >= @closes_after
  end

  def test_without_a_scheduler_the_heartbeat_never_beats
    socket = FakeSocket.new
    Boto::WebSocket::Heartbeat.new(socket:, every: EVERY, wake: -> {}).start

    assert_equal 0, socket.beats
  end

  def test_beats_until_stopped
    socket = FakeSocket.new
    stopped_at = nil
    Sync do
      heartbeat = Boto::WebSocket::Heartbeat.new(socket:, every: EVERY, wake: -> {}).start
      sleep WAIT
      heartbeat.stop
      sleep EVERY * 2
      stopped_at = socket.beats
      sleep WAIT
    end

    assert_operator stopped_at, :>=, 1
    assert_equal stopped_at, socket.beats
  end

  def test_wakes_the_reader_once_the_socket_closes
    socket = FakeSocket.new(closes_after: 2)
    woken = []
    Sync do
      Boto::WebSocket::Heartbeat.new(socket:, every: EVERY, wake: -> { woken << socket.beats }).start
      sleep WAIT
    end

    assert_equal [2], woken
    assert_equal 2, socket.beats
  end
end
