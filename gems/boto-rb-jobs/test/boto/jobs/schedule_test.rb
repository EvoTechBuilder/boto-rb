# frozen_string_literal: true

require "test_helper"
require "date"

class ScheduleTest < Minitest::Test
  NEW_YORK = "America/New_York"
  SAO_PAULO = "America/Sao_Paulo"
  HAVANA = "America/Havana"
  UTC = "UTC"

  def test_build_takes_exactly_one_of_at_and_cron
    assert_raises(Boto::Jobs::InvalidSchedule) { build(at: "02:00", cron: "0 2 * * *") }
    assert_raises(Boto::Jobs::InvalidSchedule) { build }
  end

  def test_at_must_have_two_digits_and_a_valid_time
    ["2:00", "24:00", "02:60", "02:5", "0200", "ab:cd"].each do |at|
      error = assert_raises(Boto::Jobs::InvalidSchedule, at) { build(at: at) }
      assert_includes error.message, at.inspect
    end
  end

  def test_at_is_the_daily_cron
    assert_equal "0 2 * * *", build(at: "02:00").expression
    assert_equal "30 23 * * *", build(at: "23:30").expression
  end

  def test_expression_is_the_canonical_cron_text
    assert_equal "0 2 * * 1-5", build(cron: "0   2 * * 1-5").expression
    assert_equal build(at: "02:00").expression, build(cron: "0 2 * * *").expression
  end

  def test_next_after_is_strictly_after_the_given_time
    schedule = build(at: "02:00", zone: SAO_PAULO)
    at_occurrence = zone(SAO_PAULO).local(2026, 6, 10, 2)
    assert_equal zone(SAO_PAULO).local(2026, 6, 11, 2), schedule.next_after(at_occurrence)
    assert_equal zone(SAO_PAULO).local(2026, 6, 10, 2), schedule.next_after(zone(SAO_PAULO).local(2026, 6, 10, 1, 59))
  end

  def test_last_before_is_inclusive
    schedule = build(at: "02:00", zone: SAO_PAULO)
    at_occurrence = zone(SAO_PAULO).local(2026, 6, 10, 2)
    assert_equal at_occurrence, schedule.last_before(at_occurrence)
    assert_equal zone(SAO_PAULO).local(2026, 6, 9, 2), schedule.last_before(at_occurrence - 1)
  end

  def test_next_and_last_cross_months_and_years
    schedule = build(cron: "0 0 1 * *", zone: UTC)
    assert_equal Time.utc(2027, 1, 1), schedule.next_after(Time.utc(2026, 12, 15))
    assert_equal Time.utc(2027, 1, 1), schedule.last_before(Time.utc(2027, 1, 20))
  end

  def test_leap_day_is_found_in_the_next_leap_year
    schedule = build(cron: "0 12 29 2 *", zone: UTC)
    assert_equal Time.utc(2028, 2, 29, 12), schedule.next_after(Time.utc(2027, 3, 1))
  end

  def test_leap_day_or_monday_in_february_is_found
    assert_predicate Date.new(2015, 2, 2), :monday?
    schedule = build(cron: "0 0 29 2 1", zone: UTC)
    assert_equal Time.utc(2015, 2, 2), schedule.next_after(Time.utc(2015, 1, 1))
    assert_equal Time.utc(2015, 2, 9), schedule.next_after(Time.utc(2015, 2, 2))
  end

  def test_times_come_back_in_the_zone_offset
    result = build(at: "02:00", zone: NEW_YORK).next_after(Time.utc(2026, 6, 1))
    assert_equal zone(NEW_YORK).local(2026, 6, 1, 2), result
    assert_equal(-4 * 3600, result.utc_offset)
  end

  def test_skipped_hour_runs_at_the_first_valid_minute
    schedule = build(at: "02:30", zone: NEW_YORK)
    assert_equal Time.utc(2026, 3, 8, 7), schedule.next_after(zone(NEW_YORK).local(2026, 3, 7, 12))
  end

  def test_skipped_hour_with_its_own_occurrence_counts_once
    schedule = build(cron: "0 2,3 * * *", zone: NEW_YORK)
    first = schedule.next_after(zone(NEW_YORK).local(2026, 3, 7, 12))
    assert_equal Time.utc(2026, 3, 8, 7), first
    assert_equal Time.utc(2026, 3, 9, 6), schedule.next_after(first)
  end

  def test_repeated_hour_runs_once_on_the_first_pass
    schedule = build(at: "01:30", zone: NEW_YORK)
    first = schedule.next_after(Time.utc(2026, 10, 31, 12))
    assert_equal Time.utc(2026, 11, 1, 5, 30), first
    assert_equal Time.utc(2026, 11, 2, 6, 30), schedule.next_after(first)
  end

  def test_last_before_in_a_repeated_hour_gives_the_first_pass
    schedule = build(at: "01:30", zone: NEW_YORK)
    assert_equal Time.utc(2026, 11, 1, 5, 30), schedule.last_before(Time.utc(2026, 11, 1, 6))
  end

  def test_midnight_gap_runs_at_the_first_valid_minute_of_the_day
    schedule = build(at: "00:30", zone: HAVANA)
    assert_equal Time.utc(2026, 3, 8, 5), schedule.next_after(zone(HAVANA).local(2026, 3, 7, 12))
  end

  def test_zone_without_daylight_saving_keeps_the_wall_clock
    schedule = build(at: "02:00", zone: SAO_PAULO)
    assert_equal Time.utc(2026, 11, 1, 5), schedule.next_after(Time.utc(2026, 10, 31, 12))
  end

  def test_properties_hold_for_several_expressions_zones_and_times
    expressions = ["0 2 * * 1-5", "*/15 * * * *", "30 1 * * *", "0 0 1 * *", "0 12 29 2 *", "0 0 13 * 5",
                   "10-40/10 3 * * 0,6"]
    [NEW_YORK, SAO_PAULO, UTC, HAVANA].each do |name|
      expressions.each { |expression| assert_properties(build(cron: expression, zone: name)) }
    end
  end

  def test_schedule_is_frozen
    assert_predicate build(at: "02:00"), :frozen?
  end

  private

  def build(at: nil, cron: nil, zone: UTC)
    Boto::Jobs::Schedule.build(at: at, cron: cron, zone: self.zone(zone))
  end

  def zone(name) = Boto::TimeZone.find(name)

  def assert_properties(schedule)
    start = Time.utc(2026, 1, 1)
    (0...25).each do |step|
      time = start + (step * 98_765)
      following = schedule.next_after(time)
      assert_operator following, :>, time
      assert_equal following, schedule.last_before(following)
      assert_operator schedule.next_after(following), :>, following
      assert_operator schedule.last_before(time), :<=, time
    end
  end
end
