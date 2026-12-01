# frozen_string_literal: true

require "test_helper"

class TraceContextTest < Minitest::Test
  TraceContext = Boto::Telemetry::TraceContext

  TRACE_ID = "4bf92f3577b34da6a3ce929d0e0e4736"
  PARENT_ID = "00f067aa0ba902b7"

  def test_parses_a_valid_traceparent
    assert_equal [TRACE_ID, PARENT_ID], TraceContext.parse("00-#{TRACE_ID}-#{PARENT_ID}-01")
  end

  def test_accepts_any_flags_byte
    assert_equal [TRACE_ID, PARENT_ID], TraceContext.parse("00-#{TRACE_ID}-#{PARENT_ID}-00")
  end

  def test_rejects_other_versions
    assert_nil TraceContext.parse("01-#{TRACE_ID}-#{PARENT_ID}-01")
    assert_nil TraceContext.parse("ff-#{TRACE_ID}-#{PARENT_ID}-01")
  end

  def test_rejects_wrong_sizes
    assert_nil TraceContext.parse("00-#{TRACE_ID[0, 31]}-#{PARENT_ID}-01")
    assert_nil TraceContext.parse("00-#{TRACE_ID}-#{PARENT_ID[0, 15]}-01")
    assert_nil TraceContext.parse("00-#{TRACE_ID}-#{PARENT_ID}-1")
    assert_nil TraceContext.parse("00-#{TRACE_ID}-#{PARENT_ID}-01-extra")
  end

  def test_rejects_non_hex_characters
    assert_nil TraceContext.parse("00-#{TRACE_ID.sub("4", "g")}-#{PARENT_ID}-01")
    assert_nil TraceContext.parse("00-#{TRACE_ID}-#{PARENT_ID.sub("0", "z")}-01")
  end

  def test_rejects_all_zero_ids
    assert_nil TraceContext.parse("00-#{"0" * 32}-#{PARENT_ID}-01")
    assert_nil TraceContext.parse("00-#{TRACE_ID}-#{"0" * 16}-01")
  end

  def test_returns_nil_when_the_header_is_missing
    assert_nil TraceContext.parse(nil)
    assert_nil TraceContext.parse("")
  end

  def test_new_ids_have_the_w3c_sizes
    assert_match(/\A\h{32}\z/, TraceContext.new_trace_id)
    assert_match(/\A\h{16}\z/, TraceContext.new_span_id)
  end

  def test_new_ids_differ_between_calls
    refute_equal TraceContext.new_trace_id, TraceContext.new_trace_id
    refute_equal TraceContext.new_span_id, TraceContext.new_span_id
  end
end
