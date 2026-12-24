# frozen_string_literal: true

require "test_helper"
require "support/telemetry_test_support"

class StreamsTest < Minitest::Test
  include TelemetryTestSupport

  ROUTE = "/orders/:id"
  OTHER = "/ticks"

  def setup
    @streams = Boto::Telemetry::Metrics::Streams.new
  end

  class StreamError < StandardError; end

  def row(drained, route = ROUTE) = drained[:routes].find { it[:route] == route }

  def stream_error
    StreamError.new("socket closed").tap { it.set_backtrace(["/srv/app/src/feed.rb:4:in 'each'"]) }
  end

  def test_opened_counts_the_route_and_the_resumes_apart
    @streams.opened(ROUTE, resumed: false)
    @streams.opened(ROUTE, resumed: true)
    @streams.opened(OTHER, resumed: false)

    drained = @streams.drain

    assert_equal [2, 1], [row(drained)[:opened], row(drained, OTHER)[:opened]]
    assert_equal 1, row(drained)[:resumed]
  end

  def test_each_method_counts_on_its_own_route
    @streams.opened(ROUTE, resumed: true)
    @streams.event_sent(ROUTE)
    @streams.serialization_failed(ROUTE)
    @streams.write_failed(ROUTE)
    @streams.overflow(ROUTE)
    @streams.rejected(ROUTE, :draining)
    @streams.closed(ROUTE, :end, 0.5)

    drained = @streams.drain
    row = row(drained)

    assert_equal [1, 1, 1, 1, 1, 1], row.values_at(:opened, :resumed, :events_sent, :serialization_failures,
                                                   :write_failures, :overflows)
    assert_equal 1, row[:rejected][:draining]
    assert_equal 1, row[:closed][:end]
    assert_equal [1, 0.5], [row[:duration][:count], row[:duration][:sum]]
    assert_nil row(drained, OTHER)
  end

  def test_rejections_and_closings_are_keyed_by_the_fixed_reasons
    @streams.rejected(ROUTE, :max_connections)
    @streams.closed(ROUTE, :client, 0.1)

    row = row(@streams.drain)

    assert_equal Boto::Telemetry::Metrics::Streams::REJECTIONS, row[:rejected].keys
    assert_equal Boto::Telemetry::Metrics::Streams::CLOSINGS, row[:closed].keys
    assert_equal 1, row[:rejected][:max_connections]
    assert_equal 1, row[:closed][:client]
  end

  def test_an_unknown_reason_is_ignored_and_adds_no_key
    @streams.rejected(ROUTE, :weather)
    @streams.closed(ROUTE, :weather, 0.1)

    row = row(@streams.drain)

    refute_includes row[:rejected].keys, :weather
    refute_includes row[:closed].keys, :weather
    assert_equal 0, row[:rejected].values.sum
  end

  def test_open_gauge_goes_up_and_down_and_survives_the_drain
    @streams.opened(ROUTE, resumed: false)
    @streams.opened(ROUTE, resumed: false)
    @streams.closed(ROUTE, :end, 0.2)

    assert_equal 1, @streams.drain[:open]
    assert_equal 1, @streams.drain[:open]
    assert_equal 1, @streams.open_streams
  end

  def test_drain_zeroes_the_counts_but_not_the_open_gauge
    @streams.opened(ROUTE, resumed: false)
    @streams.drain

    drained = @streams.drain

    assert_equal [], drained[:routes]
    assert_equal 1, drained[:open]
  end

  def test_drain_on_a_fresh_observer_is_empty
    assert_equal({ open: 0, routes: [] }, @streams.drain)
  end

  def test_failed_groups_the_error_with_the_others_under_get_and_no_trace
    errors = Boto::Telemetry::Metrics::Errors.new(project_dir: "/srv/app", clock: -> { Time.utc(2026, 12, 23) })
    @streams.errors = errors
    2.times { @streams.failed(ROUTE, stream_error) }

    entry = errors.drain.first

    assert_equal 2, entry[:count]
    assert_equal "StreamsTest::StreamError", entry[:class]
    assert_equal "src/feed.rb:4", entry[:location]
    assert_equal [ROUTE, "GET", nil], entry.values_at(:route, :verb, :trace_id)
  end

  def test_failed_without_an_agent_does_nothing
    assert_nil @streams.failed(ROUTE, stream_error)
  end

  def test_recording_after_the_first_event_of_a_route_allocates_nothing
    record_events = lambda do
      @streams.event_sent(ROUTE)
      @streams.rejected(ROUTE, :draining)
      @streams.closed(ROUTE, :client, 0.2)
    end
    @streams.opened(ROUTE, resumed: false)
    record_events.call # the first events of the route create its series; the measured ones come after
    3.times { allocations_during { nil } } # the first measurements allocate a little on their own

    allocated = allocations_during { 100.times { record_events.call } }

    assert_equal 0, allocated
  end
end
