# frozen_string_literal: true

require "test_helper"

class TraceContextTest < Minitest::Test
  TraceContext = Boto::Telemetry::Tracing::TraceContext

  TRACE_ID = "4bf92f3577b34da6a3ce929d0e0e4736"
  PARENT_ID = "00f067aa0ba902b7"

  def test_parses_a_valid_traceparent_with_its_sampled_flag
    assert_equal [TRACE_ID, PARENT_ID, true], TraceContext.parse("00-#{TRACE_ID}-#{PARENT_ID}-01")
  end

  def test_an_unsampled_flag_parses_as_not_sampled
    assert_equal [TRACE_ID, PARENT_ID, false], TraceContext.parse("00-#{TRACE_ID}-#{PARENT_ID}-00")
  end

  def test_the_sampled_bit_is_the_lowest_flag_bit
    assert_equal [TRACE_ID, PARENT_ID, true], TraceContext.parse("00-#{TRACE_ID}-#{PARENT_ID}-03")
    assert_equal [TRACE_ID, PARENT_ID, false], TraceContext.parse("00-#{TRACE_ID}-#{PARENT_ID}-02")
  end

  def test_format_writes_the_header_with_the_sampled_flag
    assert_equal "00-#{TRACE_ID}-#{PARENT_ID}-01", TraceContext.format(TRACE_ID, PARENT_ID, true)
    assert_equal "00-#{TRACE_ID}-#{PARENT_ID}-00", TraceContext.format(TRACE_ID, PARENT_ID, false)
  end

  def test_format_output_parses_back
    assert_equal [TRACE_ID, PARENT_ID, true], TraceContext.parse(TraceContext.format(TRACE_ID, PARENT_ID, true))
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
