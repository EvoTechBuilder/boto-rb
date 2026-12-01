# frozen_string_literal: true

require "test_helper"

class RequestLogTest < Minitest::Test
  TIME = Time.utc(2026, 12, 1, 12, 0, 0, 123_456)

  def setup
    @log = Boto::Telemetry::RequestLog.new(filter: Boto::Telemetry::Filter.new)
  end

  def line(**overrides)
    defaults = {
      project: "pedidos", method: "GET", path: "/users/42", query: nil, route: "/users/:id",
      status: 200, duration: 0.0124, trace_id: "4bf9", span_id: "00f0", time: TIME
    }
    @log.line(**defaults, **overrides)
  end

  def test_builds_valid_single_line_json
    output = line

    refute_includes output, "\n"
    assert_equal "pedidos", JSON.parse(output)["project"]
  end

  def test_keeps_keys_in_order
    keys = JSON.parse(line(query: "page=2")).keys

    assert_equal %w[time level project method route path query status duration_ms trace_id span_id], keys
  end

  def test_formats_time_as_utc_with_milliseconds
    assert_equal "2026-12-01T12:00:00.123Z", JSON.parse(line)["time"]
  end

  def test_level_is_info_below_500_and_error_from_500
    assert_equal "info", JSON.parse(line(status: 404))["level"]
    assert_equal "error", JSON.parse(line(status: 500))["level"]
  end

  def test_missing_route_is_null
    assert_nil JSON.parse(line(route: nil))["route"]
    assert_includes line(route: nil), %("route":null)
  end

  def test_omits_query_when_empty
    refute_includes line(query: nil), "query"
    refute_includes line(query: ""), "query"
  end

  def test_masks_sensitive_query
    entry = JSON.parse(line(query: "page=2&token=secret-value"))

    assert_equal "page=2&token=[FILTERED]", entry["query"]
    refute_includes line(query: "token=secret-value"), "secret-value"
  end

  def test_rounds_duration_to_one_decimal_as_float
    assert_equal 12.4, JSON.parse(line(duration: 0.0124))["duration_ms"]
    assert_equal 12.0, JSON.parse(line(duration: 0.012))["duration_ms"]
  end

  def test_omits_trace_and_span_when_nil
    entry = JSON.parse(line(trace_id: nil, span_id: nil))

    refute entry.key?("trace_id")
    refute entry.key?("span_id")
  end
end
