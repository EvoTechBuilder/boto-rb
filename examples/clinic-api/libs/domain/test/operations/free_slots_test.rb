# frozen_string_literal: true

require "test_helper"

class Domain::FreeSlotsTest < Minitest::Test
  DAY = Date.new(2030, 1, 1)
  FAR_BEFORE = Time.utc(2029, 12, 31, 8)

  def free_slots(busy: [], work_start: 9, work_end: 12, slot_minutes: 60, now: FAR_BEFORE)
    Domain::FreeSlots.call(day: DAY, work_start:, work_end:, slot_minutes:, busy:, now:)
  end

  def busy(from, to) = Domain::Interval.new(starts_at: at(*from), ends_at: at(*to))

  def at(hour, minute = 0) = Time.utc(2030, 1, 1, hour, minute)

  def starts(result) = result.value.map { |slot| slot.starts_at.strftime("%H:%M") }

  def test_lists_every_slot_of_the_shift
    assert_equal %w[09:00 10:00 11:00], starts(free_slots)
  end

  def test_leaves_out_slots_that_overlap_a_busy_interval
    assert_equal %w[09:00 11:00], starts(free_slots(busy: [busy([10], [11])]))
  end

  def test_a_busy_interval_in_the_middle_of_the_day_removes_only_its_slots
    result = free_slots(busy: [busy([10, 30], [11, 30])], work_end: 14)

    assert_equal %w[09:00 12:00 13:00], starts(result)
  end

  def test_a_day_without_a_shift_has_no_slots
    assert_empty free_slots(work_start: 12, work_end: 12).value
  end

  def test_a_leftover_part_of_a_slot_is_not_offered
    result = free_slots(work_end: 11, slot_minutes: 45)

    assert_equal %w[09:00 09:45], starts(result)
  end

  def test_slots_inside_the_minimum_notice_are_left_out
    result = free_slots(work_end: 14, now: at(9, 30))

    assert_equal %w[12:00 13:00], starts(result)
  end
end
