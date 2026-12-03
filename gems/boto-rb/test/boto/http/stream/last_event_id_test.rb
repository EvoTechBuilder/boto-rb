# frozen_string_literal: true

require "test_helper"

class StreamLastEventIdTest < Minitest::Test
  def parse(raw) = Boto::Stream::LastEventId.parse(raw)

  def test_digits_without_leading_zero_read_as_integer
    assert_equal 42, parse("42")
    assert_equal 0, parse("0")
  end

  def test_digits_with_leading_zero_stay_a_string
    assert_equal "007", parse("007")
  end

  def test_eighteen_digits_read_as_integer_and_nineteen_stay_a_string
    assert_equal 999_999_999_999_999_999, parse("999999999999999999")
    assert_equal "9999999999999999999", parse("9999999999999999999")
  end

  def test_other_text_is_kept_as_a_frozen_string
    value = parse("abc")

    assert_equal "abc", value
    assert_predicate value, :frozen?
  end

  def test_text_at_the_byte_limit_is_kept
    assert_equal "a" * 256, parse("a" * 256)
  end

  def test_text_with_line_breaks_or_nul_reads_as_nil
    assert_nil parse("a\nb")
    assert_nil parse("a\rb")
    assert_nil parse("a\0b")
  end

  def test_text_over_the_byte_limit_reads_as_nil
    assert_nil parse("a" * 257)
  end

  def test_invalid_utf8_does_not_raise
    assert_equal "\xff".dup.force_encoding("UTF-8"), parse("\xff".dup.force_encoding("UTF-8"))
  end

  def test_missing_or_empty_header_reads_as_nil
    assert_nil parse(nil)
    assert_nil parse("")
  end
end
