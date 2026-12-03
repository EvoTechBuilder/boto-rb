# frozen_string_literal: true

require "test_helper"
require "support/stream_app_fixtures"

# Runs the bodies with no fiber scheduler: a short heartbeat and deadline end each stream on the thread.
class Boto::AppStreamSnapshotTest < Minitest::Test
  include StreamAppSupport::Helpers

  QUICK = { heartbeat: 0.02, max_duration: 0.1 }.freeze

  def setup
    @error_output = StringIO.new
  end

  def test_event_published_between_subscribe_and_snapshot_reaches_the_client
    bind_store(StreamAppSupport::RacingStore.new([[:status, { "state" => "live" }, 2]]))
    body = build_app(streams: settings(**QUICK)).call(env_for("/orders/1"))[2]
    io = StreamAppSupport::FakeIO.new

    body.call(io)

    assert_includes io.text, %(id: 2\nevent: status\ndata: {"state":"live"}\n\n)
  end

  def test_duplicate_of_the_snapshot_is_skipped_when_forwarding_after_its_id
    bind_store(StreamAppSupport::RacingStore.new([[:status, { "state" => "old" }, 1],
                                                  [:status, { "state" => "live" }, 2]]))
    body = build_app(streams: settings(**QUICK)).call(env_for("/snapshot"))[2]
    io = StreamAppSupport::FakeIO.new

    body.call(io)

    assert_includes io.text, %(data: {"state":"snapshot"})
    assert_includes io.text, %(data: {"state":"live"})
    refute_includes io.text, "old"
  end

  def test_drain_closes_a_stream_parked_in_forward
    bind_store(Boto::PubSub::MemoryStore.new)
    app = build_app
    body = app.call(env_for("/orders/1"))[2]
    io = StreamAppSupport::FakeIO.new

    runner = Thread.new { body.call(io) }
    sleep 0.05
    app.drain!

    assert runner.join(1), "the stream did not end after drain!"
    assert_predicate io, :closed?
    assert_equal 0, app.streams.count
  end
end
