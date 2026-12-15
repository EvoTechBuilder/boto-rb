# frozen_string_literal: true

require "test_helper"

class BrowserCollectorTest < Minitest::Test
  Payload = Boto::Telemetry::Browser::Payload
  Collector = Boto::Telemetry::Browser::Collector
  TraceBuffer = Boto::Telemetry::Tracing::TraceBuffer
  NOW = Time.utc(2026, 12, 1, 12, 0, 0)
  TRACE_ID = "4bf92f3577b34da6a3ce929d0e0e4736"
  SPAN_ID = "00f067aa0ba902b7"
  BUCKETS = 15

  def setup
    @traces = TraceBuffer.new
    @collector = Collector.new(routes: 200, traces: @traces, clock: -> { NOW })
  end

  def test_each_view_event_counts_one_view_for_its_route
    @collector.record(page("/pedidos", [view, view]))
    @collector.record(page("/pedidos", [view]))

    row = rows_for("views").first

    assert_equal [3, 0, Array.new(BUCKETS, 0)], [row[:count], row[:sum], row[:buckets]]
  end

  def test_a_page_without_views_has_no_views_row
    @collector.record(page("/pedidos", [vital("LCP", 1820)]))

    assert_empty rows_for("views")
  end

  def test_vitals_are_recorded_in_seconds_into_the_route_buckets
    @collector.record(page("/pedidos", [vital("LCP", 1820)]))

    row = rows_for("LCP").first

    assert_equal 1, row[:count]
    assert_in_delta 1.82, row[:sum]
    assert_equal 1, row[:buckets][8] # 1.8 s < 1.82 s <= 2.5 s, a bound of the timings
  end

  def test_cls_buckets_use_the_score_and_the_sum_goes_out_as_it_is
    @collector.record(page("/pedidos", [vital("CLS", 0.1), vital("CLS", 0.3)]))

    row = rows_for("CLS").first

    assert_equal 2, row[:count]
    assert_in_delta 0.4, row[:sum], 1e-9
    assert_equal [1, 1], [row[:buckets][4], row[:buckets][10]] # 0.1 at its own bound; 0.3 at its own bound
  end

  def test_timings_use_the_vital_bounds_so_each_official_limit_is_a_bound
    @collector.record(page("/pedidos", [vital("INP", 140), vital("LCP", 4100)]))

    rows = @collector.drain[:pages]
    inp = rows.find { |row| row[:metric] == "INP" }
    lcp = rows.find { |row| row[:metric] == "LCP" }

    assert_equal BUCKETS, inp[:buckets].size
    assert_equal 1, inp[:buckets][1] # 0.1 s < 0.14 s <= 0.2 s
    assert_equal 1, lcp[:buckets][11] # 4.0 s < 4.1 s <= 5.0 s
  end

  def test_routes_past_the_limit_go_to_other
    collector = Collector.new(routes: 2, traces: @traces, clock: -> { NOW })
    %w[/a /b /c /a].each { |route| collector.record(page(route, [view])) }

    counts = collector.drain[:pages].to_h { |row| [row[:route], row[:count]] }

    assert_equal({ "/a" => 2, "/b" => 1, "(other)" => 1 }, counts)
  end

  def test_call_series_go_out_in_ms_by_ref_operation_and_status
    @collector.record(page("/pedidos", [call(ms: 62), call(ms: 38), call(status: nil, ms: 5)]))

    rows = @collector.drain[:browser_calls].sort_by { |row| row[:status].to_i }

    assert_equal [[nil, 1, 5.0], [200, 2, 100.0]], rows.map { |row| [row[:status], row[:count], row[:sum]] }
    assert_equal %w[pedidos ordersShow], [rows.first[:ref], rows.first[:operation]]
  end

  def test_error_groups_by_fingerprint_with_digits_folded_and_the_line_of_the_source
    @collector.record(page("/pedidos/:id", [error("TypeError", "x 12 is undefined", "assets/index.js:1:48211")]))
    @collector.record(page("/pedidos/:id", [error("TypeError", "x 99 is undefined", "assets/index.js:1:90")]))
    @collector.record(page("/pedidos/:id", [error("TypeError", "x 99 is undefined", "assets/index.js:2:90")]))

    groups = @collector.drain[:browser_errors]

    assert_equal 2, groups.size
    group = groups.find { |row| row[:location] == "assets/index.js:1" }
    assert_equal [2, "TypeError", "/pedidos/:id"], [group[:count], group[:class], group[:route]]
    assert_equal NOW.iso8601, group[:first_at]
    assert_equal ["at x (assets/index.js:1:48211)"], group[:backtrace]
  end

  def test_error_browsers_are_counted_per_browser
    @collector.record(page("/a", [error("TypeError", "boom", "a.js:1:1")], browser: "Chrome 131"))
    @collector.record(page("/a", [error("TypeError", "boom", "a.js:1:1")], browser: "Firefox 120"))
    @collector.record(page("/a", [error("TypeError", "boom", "a.js:1:1")], browser: "Chrome 131"))

    group = @collector.drain[:browser_errors].first

    assert_equal({ "Chrome 131" => 2, "Firefox 120" => 1 }, group[:browsers])
  end

  def test_a_call_with_trace_becomes_a_browser_span_and_a_fetch_span
    @collector.record(page("/pedidos/:id", [call(ms: 62, trace: trace)]))

    trace_hash = @traces.drain.first
    spans = trace_hash[:spans].map { |span| [span[:kind], span[:name], span[:duration], span[:id]] }

    assert_equal [TRACE_ID, nil, "/pedidos/:id", 200],
                 [trace_hash[:trace_id], trace_hash[:parent_id], trace_hash[:route], trace_hash[:status]]
    assert_equal "sample", trace_hash[:reason]
    assert_equal Time.at(1_730_000_000).utc.iso8601, trace_hash[:started_at]
    assert_equal [["browser", "/pedidos/:id", 0.062, nil], ["fetch", "pedidos.ordersShow", 0.062, SPAN_ID]], spans
  end

  def test_a_call_without_trace_pushes_no_trace
    @collector.record(page("/pedidos", [call]))

    assert_empty @traces.drain
  end

  def test_drain_hands_over_the_series_and_starts_over
    @collector.record(page("/pedidos", [view, vital("LCP", 900), call, error("TypeError", "boom", "a.js:1:1")]))

    first = @collector.drain
    second = @collector.drain

    assert_equal [2, 1, 1], [first[:pages].size, first[:browser_calls].size, first[:browser_errors].size]
    assert_equal [[], [], []], [second[:pages], second[:browser_calls], second[:browser_errors]]
  end

  def test_take_dropped_counts_refused_requests_and_zeroes_the_count
    @collector.count_dropped
    @collector.count_dropped

    assert_equal 2, @collector.take_dropped
    assert_equal 0, @collector.take_dropped
  end

  private

  def rows_for(metric) = @collector.drain[:pages].select { |row| row[:metric] == metric }

  def page(route, events, browser: "Chrome 131")
    Payload.new(route:, browser:, events:)
  end

  def view = Payload::View.new

  def vital(name, value) = Payload::Vital.new(name:, value:)

  def call(ms: 62, status: 200, trace: nil)
    Payload::Call.new(ref: "pedidos", op: "ordersShow", status:, ms:, trace:)
  end

  def trace = Payload::Trace.new(id: TRACE_ID, span: SPAN_ID, start: 1_730_000_000_000)

  def error(kind, message, source)
    Payload::JsError.new(kind:, message:, source:, stack: "at x (#{source})", unhandled: false)
  end
end
