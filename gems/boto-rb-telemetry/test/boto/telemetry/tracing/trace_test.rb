# frozen_string_literal: true

require "test_helper"

class TraceTest < Minitest::Test
  Trace = Boto::Telemetry::Tracing::Trace
  Span = Boto::Telemetry::Tracing::Span

  START = Time.utc(2026, 12, 1, 12, 0, 0)
  ORIGIN = 100.0

  def test_spans_are_stored_relative_to_the_trace_start
    trace = new_trace
    trace.add_span("sql", "SELECT ?", 100.25, 100.75)

    assert_equal [Span.new(kind: "sql", name: "SELECT ?", start: 0.25, duration: 0.5)], trace.spans
  end

  def test_spans_past_the_limit_are_counted_and_not_kept
    trace = new_trace
    (Trace::MAX_SPANS + 3).times { trace.add_span("plugin", ":auth", ORIGIN, ORIGIN + 0.5) }

    assert_equal Trace::MAX_SPANS, trace.spans.size
    assert_equal 3, trace.dropped_spans
  end

  def test_to_h_uses_the_batch_format
    trace = new_trace
    trace.add_span("operation", "Pedidos::Orders::Create", 100.25, 100.75)
    trace.finish(route: "/orders", status: 201, duration: 0.5, reason: "slow")

    assert_equal(
      {
        trace_id: "4bf92f3577b34da6a3ce929d0e0e4736", parent_id: "00f067aa0ba902b7", verb: "POST",
        route: "/orders", path: "/orders", status: 201, started_at: "2026-12-01T12:00:00Z",
        duration: 0.5, reason: "slow",
        spans: [{ kind: "operation", name: "Pedidos::Orders::Create", start: 0.25, duration: 0.5 }]
      },
      trace.to_h
    )
  end

  def test_started_at_is_formatted_in_utc_without_changing_the_time
    local = START.getlocal("-03:00")
    trace = Trace.new(trace_id: "a", parent_id: nil, verb: "GET", path: "/", started_at: local, clock: -> { ORIGIN })
    trace.finish(route: nil, status: 404, duration: 0.1, reason: "all")

    assert_equal "2026-12-01T12:00:00Z", trace.to_h[:started_at]
    assert_equal "-03:00", local.strftime("%:z")
  end

  def test_route_is_null_when_no_route_matched
    trace = new_trace
    trace.finish(route: nil, status: 404, duration: 0.01, reason: "sample")

    assert_nil trace.to_h[:route]
    assert_equal 404, trace.to_h[:status]
  end

  private

  def new_trace
    Trace.new(
      trace_id: "4bf92f3577b34da6a3ce929d0e0e4736", parent_id: "00f067aa0ba902b7", verb: "POST", path: "/orders",
      started_at: START, clock: -> { ORIGIN }
    )
  end
end
