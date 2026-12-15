# frozen_string_literal: true

require "test_helper"

class PayloadTest < Minitest::Test
  Payload = Boto::Telemetry::Browser::Payload
  OPERATIONS = Set["pedidos.ordersShow"].freeze
  TRACE_ID = "4bf92f3577b34da6a3ce929d0e0e4736"
  SPAN_ID = "00f067aa0ba902b7"

  def setup
    @filter = Boto::Telemetry::Filter.new
  end

  def test_parses_the_three_kinds_of_event
    payload = parse([vital, call(trace: valid_trace), error])

    assert_equal "/pedidos/:id", payload.route
    assert_equal "Chrome 131", payload.browser
    assert_equal [Payload::Vital, Payload::Call, Payload::JsError], payload.events.map(&:class)
    assert_equal Payload::Trace.new(id: TRACE_ID, span: SPAN_ID, start: 1_730_000_000_000),
                 payload.events[1].trace
  end

  def test_result_and_events_are_frozen
    payload = parse([vital])

    assert_predicate payload, :frozen?
    assert_predicate payload.events, :frozen?
  end

  def test_accepts_a_body_of_exactly_64_kib
    base = envelope([])
    body = base + (" " * (Payload::MAX_BYTES - base.bytesize))

    assert_equal [], Payload.parse(body, operations: OPERATIONS, filter: @filter).events
  end

  def test_rejects_a_body_over_64_kib
    body = envelope([]) + (" " * Payload::MAX_BYTES)

    assert_invalid(/larger than 65536 bytes/, body)
  end

  def test_rejects_invalid_json
    assert_invalid(/not valid JSON/, "{not json")
  end

  def test_rejects_json_that_is_not_an_object
    assert_invalid(/JSON object/, "[]")
  end

  def test_rejects_a_version_other_than_1
    assert_invalid(/unsupported version/, JSON.generate(v: 2, route: "/", events: []))
    assert_invalid(/unsupported version/, JSON.generate(route: "/", events: []))
  end

  def test_accepts_exactly_200_events_and_rejects_201
    events = Array.new(200) { vital }

    assert_equal 200, parse(events).events.size
    assert_invalid(/more than 200 events/, envelope(events + [vital]))
  end

  def test_vitals_accept_the_range_limits
    events = parse([vital("LCP", 0), vital("TTFB", 60_000), vital("CLS", 10)]).events

    assert_equal [0, 60_000, 10], events.map(&:value)
  end

  def test_vitals_out_of_range_are_dropped
    events = parse([vital("LCP", 60_001), vital("INP", -1), vital("CLS", 10.5), vital("FCP", 1)]).events

    assert_equal [1], events.map(&:value)
  end

  def test_unknown_vital_name_is_dropped
    assert_empty parse([vital("FID", 10)]).events
  end

  def test_view_event_is_kept_without_fields
    events = parse([{ "t" => "view" }, { "t" => "view", "extra" => 1 }]).events

    assert_equal [Payload::View.new, Payload::View.new], events
  end

  def test_call_with_known_operation_is_kept
    event = parse([call]).events.first

    assert_equal ["pedidos", "ordersShow", 200, 62], [event.ref, event.op, event.status, event.ms]
  end

  def test_call_with_unknown_operation_is_dropped
    assert_empty parse([call(op: "ordersDelete")]).events
  end

  def test_call_status_range_limits
    assert_equal [100, 599], parse([call(status: 100), call(status: 599)]).events.map(&:status)
    assert_empty parse([call(status: 99), call(status: 600), call(status: 200.5)]).events
  end

  def test_call_ms_range_limits
    assert_equal [0, 60_000], parse([call(ms: 0), call(ms: 60_000)]).events.map(&:ms)
    assert_empty parse([call(ms: -1), call(ms: 60_001)]).events
  end

  def test_trace_with_invalid_id_is_removed_and_the_call_is_kept
    event = parse([call(trace: valid_trace.merge("id" => "xyz"))]).events.first

    assert_nil event.trace
    assert_equal 200, event.status
  end

  def test_trace_with_wrong_span_length_is_removed
    event = parse([call(trace: valid_trace.merge("span" => "00f0"))]).events.first

    assert_nil event.trace
  end

  def test_trace_with_negative_start_is_removed
    event = parse([call(trace: valid_trace.merge("start" => -1))]).events.first

    assert_nil event.trace
  end

  def test_trace_that_is_not_an_object_is_removed
    event = parse([call(trace: "abc")]).events.first

    assert_nil event.trace
  end

  def test_error_message_goes_through_the_filter
    event = parse([error(message: "login failed token=abc123")]).events.first

    assert_equal "login failed token=[FILTERED]", event.message
  end

  def test_email_is_masked_in_message_and_stack
    event = parse([error(message: "send to ana@example.com failed", stack: "at x (mail ana@example.com)")]).events.first

    assert_equal "send to [email] failed", event.message
    assert_equal "at x (mail [email])", event.stack
  end

  def test_card_and_cpf_numbers_are_masked
    event = parse([error(message: "card 4111 1111 1111 1111", stack: "cpf 123.456.789-09")]).events.first

    assert_equal "card [number]", event.message
    assert_equal "cpf [number]", event.stack
  end

  def test_short_numbers_such_as_line_column_and_status_stay
    event = parse([error(message: "HTTP 422", source: "assets/index.js:1:48211",
                         stack: "at assets/index.js:1:48211")]).events.first

    assert_equal "HTTP 422", event.message
    assert_equal "assets/index.js:1:48211", event.source
    assert_equal "at assets/index.js:1:48211", event.stack
  end

  def test_query_pair_with_sensitive_name_is_masked_in_stack
    event = parse([error(stack: "at fetch /api?token=abc123\nat run")]).events.first

    assert_equal "at fetch /api?token=[FILTERED]\nat run", event.stack
  end

  def test_error_stack_keeps_the_first_50_lines
    stack = Array.new(60) { |index| "at line #{index}" }.join("\n")
    event = parse([error(stack: stack)]).events.first

    assert_equal 50, event.stack.lines.size
    assert_equal "at line 49", event.stack.lines.last.chomp
  end

  def test_error_unhandled_is_true_only_for_true
    events = parse([error(unhandled: true), error(unhandled: "yes"), error(unhandled: nil)]).events

    assert_equal [true, false, false], events.map(&:unhandled)
  end

  def test_error_source_and_stack_may_be_empty_or_missing
    event = parse([error(source: "", stack: nil)]).events.first

    assert_equal "", event.source
    assert_nil event.stack
  end

  def test_error_without_message_or_source_is_kept_with_empty_text
    data = error
    data.delete("message")
    data.delete("source")
    event = parse([data]).events.first

    assert_equal ["", ""], [event.message, event.source]
  end

  def test_route_keeps_only_the_path
    payload = parse_with(route: "/pedidos/:id?tab=items#top")

    assert_equal "/pedidos/:id", payload.route
  end

  def test_route_over_512_characters_rejects_the_batch
    assert_invalid(/route must be/, envelope([], route: "/#{'a' * 512}"))
  end

  def test_route_that_is_empty_after_the_cut_rejects_the_batch
    assert_invalid(/route must be/, envelope([], route: "?tab=1"))
  end

  def test_kind_over_256_characters_drops_the_event
    assert_empty parse([error(kind: "E" * 257)]).events
    assert_equal 1, parse([error(kind: "E" * 256)]).events.size
  end

  def test_message_over_1000_characters_drops_the_event
    assert_empty parse([error(message: "m" * 1001)]).events
  end

  def test_ref_over_128_characters_drops_the_event
    assert_empty parse([call(ref: "p" * 129)]).events
  end

  def test_unknown_event_type_and_non_object_event_are_dropped
    assert_empty parse([{ "t" => "other" }, "vital", nil]).events
  end

  def test_browser_is_normalized_to_family_and_major_version
    assert_equal "Chrome 131", parse_with(browser: "Chrome 131.0.6778").browser
    assert_equal "Firefox 133", parse_with(browser: "Firefox 133.0").browser
    assert_equal "Samsung Internet 25", parse_with(browser: "Samsung Internet 25.0").browser
  end

  def test_browser_comes_from_the_user_agent_the_agent_sends
    {
      "Mozilla/5.0 (Macintosh) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.6778.86 Safari/537.36" => "Chrome 131",
      "Mozilla/5.0 (Windows NT 10.0) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36 Edg/131.0.2903.70" => "Edge 131",
      "Mozilla/5.0 (Windows NT 10.0) AppleWebKit/537.36 Chrome/130.0.0.0 Safari/537.36 OPR/115.0.0.0" => "Opera 115",
      "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 SamsungBrowser/26.0 Chrome/122.0 Mobile Safari/537.36" =>
        "Samsung Internet 26",
      "Mozilla/5.0 (Macintosh; rv:133.0) Gecko/20100101 Firefox/133.0" => "Firefox 133",
      "Mozilla/5.0 (Macintosh) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Safari/605.1.15" => "Safari 18",
      "Mozilla/5.0 (iPhone) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Mobile/15E148 Safari/604.1" =>
        "Safari 17"
    }.each { |agent, expected| assert_equal expected, parse_with(browser: agent).browser, agent }
  end

  def test_unknown_or_missing_browser_becomes_other
    assert_equal "Other", parse_with(browser: "Lynx 2.9").browser
    assert_equal "Other", parse_with(browser: "Chrome1310").browser
    assert_equal "Other", parse_with(browser: nil).browser
  end

  private

  def parse(events) = parse_with(events: events)

  def parse_with(events: [], **fields)
    body = JSON.generate(envelope_hash(events, **fields))
    Payload.parse(body, operations: OPERATIONS, filter: @filter)
  end

  def envelope(events, **fields) = JSON.generate(envelope_hash(events, **fields))

  def envelope_hash(events, route: "/pedidos/:id", browser: "Chrome 131.0.6778")
    { v: 1, route: route, browser: browser, events: events }
  end

  def assert_invalid(message, body)
    error = assert_raises(Payload::Invalid) { Payload.parse(body, operations: OPERATIONS, filter: @filter) }
    assert_match message, error.message
  end

  def vital(name = "LCP", value = 1820) = { "t" => "vital", "name" => name, "value" => value }

  def call(ref: "pedidos", op: "ordersShow", status: 200, ms: 62, trace: nil)
    event = { "t" => "call", "ref" => ref, "op" => op, "status" => status, "ms" => ms }
    trace.nil? ? event : event.merge("trace" => trace)
  end

  def error(kind: "TypeError", message: "boom", source: "assets/index.js:1:48211", stack: "at x", unhandled: false)
    { "t" => "error", "kind" => kind, "message" => message, "source" => source, "stack" => stack,
      "unhandled" => unhandled }
  end

  def valid_trace = { "id" => TRACE_ID, "span" => SPAN_ID, "start" => 1_730_000_000_000 }
end
