# frozen_string_literal: true

require "test_helper"
require "date"

class CronTest < Minitest::Test
  INVALID_EXPRESSIONS = [
    "0 2 * *", "0 2 * * * *", "60 * * * *", "* 24 * * *", "* * 0 * *", "* * 32 * *",
    "* * * 0 *", "* * * 13 *", "* * * * 8", "5-1 * * * *", "*/0 * * * *", "1,,2 * * * *",
    "a * * * *", "1.5 * * * *", "-5 * * * *", "*/ * * * *", "1/5 * * * *", "1-2-3 * * * *",
    "0 0 * * MON", "0 0 * JAN *", "@daily", ""
  ].freeze

  def test_star_takes_the_whole_range
    assert_equal 96, cron("*/15 * * * *").times.size
    assert_equal [[0, 0], [0, 1]], cron("0-1 0 * * *").times
  end

  def test_number_and_list
    assert_equal [[8, 0], [8, 30], [20, 0], [20, 30]], cron("0,30 8,20 * * *").times
  end

  def test_range
    assert_equal [[9, 0], [10, 0], [11, 0]], cron("0 9-11 * * *").times
  end

  def test_step_over_star_and_over_a_range
    assert_equal [[0, 10], [0, 20], [0, 30], [0, 40]], cron("10-40/10 0 * * *").times
  end

  def test_sunday_is_zero_or_seven
    assert cron("0 0 * * 0").matches_date?(sunday)
    assert cron("0 0 * * 7").matches_date?(sunday)
    refute cron("0 0 * * 7").matches_date?(monday)
  end

  def test_month_range_with_step
    cron = cron("0 0 1 1-3/2 *")
    assert cron.matches_date?(Date.new(2026, 1, 1))
    assert cron.matches_date?(Date.new(2026, 3, 1))
    refute cron.matches_date?(Date.new(2026, 2, 1))
  end

  def test_day_of_month_or_day_of_week_when_both_are_restricted
    cron = cron("0 0 13 * 5")
    assert cron.matches_date?(Date.new(2026, 3, 6)) # a Friday
    assert cron.matches_date?(Date.new(2026, 3, 13)) # the 13th, a Friday too
    refute cron.matches_date?(Date.new(2026, 3, 12))
    refute cron.matches_date?(Date.new(2026, 3, 15)) # a Sunday
  end

  def test_only_day_of_month_restricted_means_and_with_any_weekday
    cron = cron("0 0 13 * *")
    assert cron.matches_date?(Date.new(2026, 3, 13))
    refute cron.matches_date?(Date.new(2026, 3, 6))
  end

  def test_only_day_of_week_restricted
    cron = cron("0 0 * * 5")
    assert cron.matches_date?(Date.new(2026, 3, 6))
    refute cron.matches_date?(Date.new(2026, 3, 12))
  end

  def test_leap_day_is_accepted
    assert cron("0 12 29 2 *").matches_date?(Date.new(2028, 2, 29))
    refute cron("0 12 29 2 *").matches_date?(Date.new(2027, 2, 28))
  end

  def test_leap_day_on_a_weekday_is_accepted
    assert_equal [[0, 0]], cron("0 0 29 2 1").times
  end

  def test_impossible_dates_are_refused
    ["0 0 31 2 *", "0 0 30 2 *", "0 0 31 4,6 *"].each do |expression|
      error = assert_raises(Boto::Jobs::InvalidSchedule) { Boto::Jobs::Cron.parse(expression) }
      assert_includes error.message, "never occurs"
    end
  end

  def test_an_impossible_day_of_month_is_fine_when_the_weekday_is_restricted
    assert Boto::Jobs::Cron.parse("0 0 31 2 1")
  end

  def test_invalid_expressions_are_refused_citing_the_expression
    INVALID_EXPRESSIONS.each do |expression|
      error = assert_raises(Boto::Jobs::InvalidSchedule, expression) { Boto::Jobs::Cron.parse(expression) }
      assert_includes error.message, expression.inspect
    end
  end

  def test_the_error_names_the_field
    error = assert_raises(Boto::Jobs::InvalidSchedule) { Boto::Jobs::Cron.parse("60 * * * *") }
    assert_includes error.message, "minute field"
    assert_includes error.message, "outside 0-59"
  end

  def test_reversed_range_and_zero_step_are_named
    assert_includes assert_raises(Boto::Jobs::InvalidSchedule) { cron("5-1 * * * *") }.message, "reversed range"
    assert_includes assert_raises(Boto::Jobs::InvalidSchedule) { cron("*/0 * * * *") }.message, "positive number"
  end

  def test_names_are_refused_with_a_clear_message
    error = assert_raises(Boto::Jobs::InvalidSchedule) { cron("0 0 * * MON") }
    assert_includes error.message, "not supported"
  end

  def test_extra_spaces_are_collapsed_in_the_expression
    assert_equal "0 2 * * 1-5", cron("  0   2 * *  1-5 ").expression
  end

  def test_cron_is_frozen
    assert_predicate cron("0 2 * * *"), :frozen?
  end

  private

  def cron(expression) = Boto::Jobs::Cron.parse(expression)

  def sunday = Date.new(2026, 3, 1)

  def monday = Date.new(2026, 3, 2)
end
