# frozen_string_literal: true

require "test_helper"
require "support/server_sockets_helpers"
require "support/server_sockets_shop"

class Boto::CLI::ServerSocketsTest < Minitest::Test
  include ServerSocketsHelpers

  ECHO = "/echo"
  ACCEPT = "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="
  PROBLEM_TYPE = "application/problem+json"
  SHORT_MAX_DURATION = 1
  GRACE = 1.5
  SHORT_DRAIN = 0.3
  PUMP_SECONDS = 2.5
  FLOOD_SETTLE = 0.3
  OVERSIZED_BYTES = 1024 * 1024
  # After the offence the client keeps sending more than the server reads at once, so the close meets bytes still
  # in the kernel buffer; small messages would all fit in the server's read buffer and hide a reset.
  BULK_COUNT = 1_100
  BULK_TEXT = "x" * 900
  REPEATS = 20
  CLOSE_DEADLINE = 2
  # Two windows of one second: the 6th and the 11th message of the burst each wait for the next one.
  BURST_COUNT = 12
  BURST_MIN_SECONDS = 1.5
  SLOW_MESSAGES = 8
  SLOW_PACE = 0.25

  def test_echoes_each_message_back
    serve(build_app) do |_drain|
      client = connect(ECHO)
      client.send_event("say", { "text" => "hi" })

      assert_equal({ "event" => "say", "data" => { "text" => "hi" } }, client.read_event)
      client.close
    end
  end

  def test_upgrade_answers_101_with_the_accept_digest_and_the_subprotocol
    serve(build_app) do |_drain|
      client = connect(ECHO)

      assert_equal 101, client.status
      assert_equal ACCEPT, client.headers["sec-websocket-accept"]
      assert_equal BOTO_V1, client.headers["sec-websocket-protocol"]
      client.close
    end
  end

  def test_missing_endpoint_answers_404_as_problem_json
    serve(build_app) do |_drain|
      client = connect("/gone")

      assert_equal 404, client.status
      assert_equal PROBLEM_TYPE, client.headers["content-type"]
      client.close
    end
  end

  def test_plain_get_answers_426_as_problem_json
    serve(build_app) do |_drain|
      client = connect(ECHO, upgrade: false)

      assert_equal 426, client.status
      assert_equal PROBLEM_TYPE, client.headers["content-type"]
      assert_equal "13", client.headers["sec-websocket-version"]
      client.close
    end
  end

  def test_the_handshake_logs_no_hop_header_warning
    output = console_output do
      serve(build_app) do |_drain|
        upgraded = connect(ECHO)
        upgraded.close
        refused = connect(ECHO, upgrade: false)
        refused.close
      end
    end

    refute_includes output, "Ignoring hop headers"
  end

  def test_a_silent_client_that_answers_pings_outlives_the_io_timeout
    serve(build_app(streams: streams(LONG_MAX_DURATION))) do |_drain|
      client = connect(ECHO)
      client.pump(PUMP_SECONDS)

      assert_operator client.pings_answered, :positive?
      client.send_event("say", { "text" => "still here" })
      assert_equal({ "event" => "say", "data" => { "text" => "still here" } }, client.read_event)
      client.close
    end
  end

  def test_a_client_that_does_not_answer_pings_is_cut_near_the_io_timeout_with_1001_and_frees_its_slot
    app = build_app(streams: streams(LONG_MAX_DURATION))
    serve(app) do |_drain|
      client = connect(ECHO, respond_to_pings: false)
      assert_equal 1, app.streams.count

      freed_after = seconds_until_free(app, IO_TIMEOUT + GRACE)
      assert_equal 1001, client.read_close, "a silent client must be told to reconnect, not closed with 1000"
      client.close

      assert_operator freed_after, :<, IO_TIMEOUT + GRACE, "the slot must come back near the io timeout"
    end
  end

  def test_max_duration_closes_with_going_away
    serve(build_app(streams: streams(SHORT_MAX_DURATION))) do |_drain|
      client = connect(ECHO)
      started = monotonic_now

      assert_equal 1001, client.read_close
      assert_operator monotonic_now - started, :<, SHORT_MAX_DURATION + GRACE
      client.close
    end
  end

  def test_drain_closes_an_open_socket_with_1001_and_returns_true_after_it_ends
    app = build_app(streams: streams(LONG_MAX_DURATION))
    serve(app) do |drain|
      client = connect(ECHO)
      task = drain.call(GENEROUS)

      assert_equal 1001, client.read_close
      assert task.wait, "the drain must report that the socket ended in time"
      assert_equal 0, app.streams.count
      client.close
    end
  end

  def test_drain_cuts_a_block_that_outlasts_the_timeout_and_returns_false
    app = build_app(streams: streams(LONG_MAX_DURATION))
    serve(app) do |drain|
      client = connect("/hold")
      task = drain.call(SHORT_DRAIN)

      refute task.wait, "a block that never ends must make the drain report a cut"
      assert_operator seconds_until_free(app, CLOSE_DEADLINE), :<, CLOSE_DEADLINE
      client.close
    end
  end

  def test_a_client_that_does_not_read_does_not_delay_the_drain_past_two_seconds
    app = build_app(streams: streams(LONG_MAX_DURATION))
    serve(app) do |drain|
      client = connect("/flood")
      sleep FLOOD_SETTLE
      started = monotonic_now
      task = drain.call(GENEROUS * 3)
      drained = task.wait

      assert_operator monotonic_now - started, :<, GENEROUS, "a stuck client must not hold the drain"
      assert drained
      client.close
    end
  end

  def test_an_oversized_message_gets_close_1009_not_a_reset
    serve(build_app) do |_drain|
      REPEATS.times do
        client = connect(ECHO)
        write_until_closed { client.send_text("x" * OVERSIZED_BYTES) }

        assert_equal 1009, client.read_close
        client.close
      end
    end
  end

  def test_a_burst_of_frames_over_ten_times_the_limit_gets_close_1008_not_a_reset
    serve(build_app) do |_drain|
      REPEATS.times do
        client = connect(ECHO)
        write_until_closed { BULK_COUNT.times { client.send_frame(::Protocol::WebSocket::PingFrame) } }

        assert_equal 1008, client.read_close
        client.close
      end
    end
  end

  def test_a_burst_over_messages_per_second_is_echoed_in_order_and_slowed_not_closed
    serve(build_app) do |_drain|
      client = connect(ECHO)
      started = monotonic_now
      BURST_COUNT.times { |i| client.send_event("say", { "text" => i.to_s }) }
      echoed = Array.new(BURST_COUNT) { client.read_event.dig("data", "text") }
      elapsed = monotonic_now - started

      assert_equal((0...BURST_COUNT).map(&:to_s), echoed)
      assert_operator elapsed, :>=, BURST_MIN_SECONDS, "the messages past the limit must wait for the next window"
      client.close
    end
  end

  def test_a_slow_block_keeps_a_client_that_sends_under_the_limit
    serve(build_app) do |_drain|
      client = connect("/slow")
      SLOW_MESSAGES.times do |i|
        client.send_event("say", { "text" => i.to_s })
        sleep SLOW_PACE
      end
      echoed = Array.new(SLOW_MESSAGES) { client.read_event.dig("data", "text") }

      assert_equal((0...SLOW_MESSAGES).map(&:to_s), echoed)
      client.close
    end
  end

  def test_malformed_json_gets_close_1007_not_a_reset
    serve(build_app) do |_drain|
      REPEATS.times do
        client = connect(ECHO)
        write_until_closed do
          client.send_text("{not json")
          BULK_COUNT.times { client.send_event("say", { "text" => BULK_TEXT }) }
        end

        assert_equal 1007, client.read_close
        client.close
      end
    end
  end

  def test_a_binary_message_gets_close_1003_not_a_reset
    serve(build_app) do |_drain|
      REPEATS.times do
        client = connect(ECHO)
        write_until_closed do
          client.send_frame(::Protocol::WebSocket::BinaryFrame, "\x00\x01".b)
          BULK_COUNT.times { client.send_event("say", { "text" => BULK_TEXT }) }
        end

        assert_equal 1003, client.read_close
        client.close
      end
    end
  end

  def test_close_with_reconnect_sends_going_away
    serve(build_app) do |_drain|
      client = connect("/leave")

      assert_equal 1001, client.read_close
      client.close
    end
  end

  def test_a_subscription_opened_inside_the_block_closes_with_the_connection
    store = bind_store
    app = build_app
    serve(app) do |_drain|
      client = connect("/subscribing")
      client.send_event("say", { "text" => "hi" })
      client.read_event

      assert_equal 1, store.channel_count
      client.close

      assert wait_until(CLOSE_DEADLINE) { store.channel_count.zero? }, "the subscription must close with the socket"
      assert wait_until(CLOSE_DEADLINE) { slots_taken(app).zero? }, "the slot must come back"
    end
  end

  def test_revoking_access_closes_with_1001_frees_the_slot_and_subscriptions_and_logs_nothing
    store = bind_store
    output = StringIO.new
    app = build_app(error_output: output)
    serve(app) do |_drain|
      client = connect("/revoke")
      assert wait_until(CLOSE_DEADLINE) { store.channel_count == 2 }, "both channels must be subscribed"
      store.publish("room", Boto::PubSub.encode("say", { "text" => "hi" }, nil))
      assert_equal({ "event" => "say", "data" => { "text" => "hi" } }, client.read_event)

      store.publish("access", Boto::PubSub.encode("revoked", {}, nil))
      assert_equal 1001, client.read_close
      assert wait_until(CLOSE_DEADLINE) { store.channel_count.zero? }, "the subscriptions must close with the socket"
      assert wait_until(CLOSE_DEADLINE) { slots_taken(app).zero? }, "the slot must come back"
      client.close
    end
    assert_empty output.string
  end
end
