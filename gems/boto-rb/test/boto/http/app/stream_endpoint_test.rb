# frozen_string_literal: true

require "test_helper"
require "async"
require "support/stream_app_fixtures"

class Boto::AppStreamEndpointTest < Minitest::Test
  include StreamAppSupport::Helpers

  def setup
    @error_output = StringIO.new
    @store = bind_store(Boto::PubSub::MemoryStore.new)
  end

  def test_stream_answers_200_with_sse_headers_and_a_body_that_is_not_enumerable
    status, headers, body = build_app.call(env_for("/orders/1"))

    assert_equal 200, status
    assert_equal "text/event-stream", headers["content-type"]
    assert_equal "no-cache", headers["cache-control"]
    assert_equal "no", headers["x-accel-buffering"]
    refute_respond_to body, :each
    assert_respond_to body, :call
    body.close
  end

  def test_body_runs_the_block_and_writes_the_events
    body = build_app.call(env_for("/ticks"))[2]
    io = StreamAppSupport::FakeIO.new

    body.call(io)

    assert_includes io.text, %(event: status\ndata: {"state":"ready"}\n\n)
    assert_includes io.text, "event: boto.end"
    assert_predicate io, :closed?
  end

  def test_last_event_id_reaches_the_block_as_last_id
    body = build_app.call(env_for("/resume", "HTTP_LAST_EVENT_ID" => "7"))[2]
    io = StreamAppSupport::FakeIO.new

    body.call(io)

    assert_includes io.text, %(data: {"state":"7"})
  end

  def test_subscription_adopted_by_the_stream_stays_open_until_it_closes
    body = build_app.call(env_for("/orders/1"))[2]

    assert_equal 1, @store.channel_count
    body.close
    assert_equal 0, @store.channel_count
  end

  def test_not_found_after_subscribe_leaves_no_subscriber
    status, = build_app.call(env_for("/orders/404"))

    assert_equal 404, status
    assert_equal 0, @store.channel_count
  end

  def test_call_that_raises_closes_the_subscriptions_it_opened
    status, = build_app.call(env_for("/crash"))

    assert_equal 500, status
    assert_equal 0, @store.channel_count
  end

  def test_endpoint_with_events_that_returns_a_value_is_a_500
    status, headers, = build_app.call(env_for("/plain"))

    assert_equal 500, status
    assert_equal "application/problem+json", headers["content-type"]
    assert_includes @error_output.string, "must return stream"
  end

  def test_stream_without_a_block_is_an_argument_error
    endpoint = StreamAppShop::Ticks.new({})

    assert_raises(ArgumentError) { endpoint.send(:stream) }
  end

  def test_full_registry_refuses_with_503_and_retry_after
    app = build_app(streams: settings(max_connections: 1, max_per_client: 1))
    held = app.call(env_for("/orders/1"))[2]

    status, headers, body = app.call(env_for("/orders/1"))

    assert_equal 503, status
    assert_equal "5", headers["retry-after"]
    assert_equal "application/problem+json", headers["content-type"]
    assert_equal "too many open streams", JSON.parse(body.first)["detail"]
    held.close
  end

  def test_client_over_its_limit_gets_429_while_others_still_get_200
    app = build_app(streams: settings(max_connections: 5, max_per_client: 1))
    held = app.call(env_for("/orders/1", "REMOTE_ADDR" => "203.0.113.7"))[2]

    status, headers, body = app.call(env_for("/orders/1", "REMOTE_ADDR" => "203.0.113.7"))
    other, = app.call(env_for("/orders/1", "REMOTE_ADDR" => "203.0.113.8"))

    assert_equal 429, status
    assert_equal "5", headers["retry-after"]
    assert_equal "too many open streams for this client", JSON.parse(body.first)["detail"]
    assert_equal 200, other
    held.close
  end

  def test_visitors_behind_a_private_ingress_keep_one_limit_each
    app = build_app(streams: settings(max_connections: 5, max_per_client: 1))
    ingress = { "REMOTE_ADDR" => "10.0.0.2" }
    held = app.call(env_for("/orders/1", **ingress, "HTTP_X_FORWARDED_FOR" => "203.0.113.7"))[2]

    other, = app.call(env_for("/orders/1", **ingress, "HTTP_X_FORWARDED_FOR" => "203.0.113.8"))

    assert_equal 200, other
    held.close
  end

  def test_draining_app_refuses_new_streams_with_503
    app = build_app
    app.drain!

    status, headers, body = app.call(env_for("/orders/1"))

    assert_equal 503, status
    assert_equal "5", headers["retry-after"]
    assert_equal "server is draining", JSON.parse(body.first)["detail"]
    assert_equal 0, app.streams.count
  end

  def test_head_closes_the_stream_and_releases_its_slot_and_subscriptions
    app = build_app

    status, _headers, body = app.call(env_for("/orders/1", method: "HEAD"))

    assert_equal 200, status
    assert_equal [], body
    assert_equal 0, app.streams.count
    assert_equal 0, @store.channel_count
  end

  def test_subscription_opened_in_the_block_is_open_while_the_block_runs
    body = build_app.call(env_for("/lazy"))[2]
    io = StreamAppSupport::CountingIO.new(@store)

    body.call(io)

    assert_includes io.counts, 1
  end

  def test_subscription_opened_in_the_block_is_closed_when_the_block_ends
    body = build_app.call(env_for("/lazy"))[2]

    body.call(StreamAppSupport::FakeIO.new)

    assert_equal 0, @store.channel_count
  end

  def test_subscription_opened_in_the_block_is_closed_when_the_block_fails
    body = build_app.call(env_for("/lazy/crash"))[2]

    body.call(StreamAppSupport::FakeIO.new)

    assert_equal 0, @store.channel_count
  end

  def test_drain_closes_a_subscription_opened_in_the_block
    app = build_app
    body = app.call(env_for("/lazy/hold"))[2]

    Sync do |task|
      stream_task = task.async { body.call(StreamAppSupport::FakeIO.new) }
      sleep 0.01
      app.drain!
      stream_task.wait
    end

    assert_equal 0, @store.channel_count
  end

  def test_adopted_subscription_is_open_while_the_block_runs_and_closed_after
    body = build_app.call(env_for("/emitting"))[2]
    io = StreamAppSupport::CountingIO.new(@store)

    body.call(io)

    assert_includes io.counts, 1
    assert_equal 0, @store.channel_count
  end

  def test_subscription_left_unadopted_is_closed_before_the_block_runs
    body = build_app.call(env_for("/orphan"))[2]
    io = StreamAppSupport::CountingIO.new(@store)

    body.call(io)

    refute_includes io.counts, 1
  end
end
