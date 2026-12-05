# frozen_string_literal: true

require "test_helper"

class HelpersTest < Minitest::Test
  Helpers = Boto::Web::Helpers

  def test_number_groups_thousands_and_writes_decimals_with_comma
    assert_equal "1.234,50", Helpers.number(BigDecimal("1234.5"), precision: 2)
    assert_equal "1.234.567", Helpers.number(1_234_567)
  end

  def test_number_rounds_half_up
    assert_equal "3", Helpers.number(BigDecimal("2.5"))
    assert_equal "0,13", Helpers.number(BigDecimal("0.125"), precision: 2)
  end

  def test_currency_has_the_symbol_and_two_decimals
    assert_equal "R$ 10,00", Helpers.currency(BigDecimal("10"))
  end

  def test_pluralize_adds_only_an_s
    assert_equal "1 item", Helpers.pluralize(1, "item")
    assert_equal "2 items", Helpers.pluralize(2, "item")
  end

  def test_date_and_time_write_the_iso_day_and_the_clock
    moment = Time.new(2026, 12, 5, 14, 30, 0, "-03:00")

    assert_equal "2026-12-05", Helpers.date(Date.new(2026, 12, 5))
    assert_equal "2026-12-05", Helpers.date(moment)
    assert_equal "14:30", Helpers.time(moment)
  end

  def test_truncate_keeps_the_length_with_the_dots
    assert_equal "abcde...", Helpers.truncate("abcdefghij", length: 8)
    assert_equal "abc", Helpers.truncate("abc", length: 8)
  end
end
