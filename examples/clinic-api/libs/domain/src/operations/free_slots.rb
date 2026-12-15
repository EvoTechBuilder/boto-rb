# frozen_string_literal: true

class Domain::FreeSlots < Boto::Operation
  SECONDS_PER_MINUTE = 60

  # Times are UTC: the clinic's timezone is not modeled yet.
  def call
    input => { day:, work_start:, work_end:, slot_minutes:, busy:, now: }
    step = slot_minutes * SECONDS_PER_MINUTE
    first = hour_of(day, work_start)
    count = [(hour_of(day, work_end) - first).div(step), 0].max
    slots = Array.new(count) { |index| Domain::Interval.new(starts_at: first + (index * step), ends_at: first + ((index + 1) * step)) }

    success(slots.select { |slot| bookable?(slot, busy, now) })
  end

  private

  def bookable?(slot, busy, now)
    Domain::CheckBooking.call(starts_at: slot.starts_at, ends_at: slot.ends_at, busy:, now:).success?
  end

  def hour_of(day, hour) = Time.utc(day.year, day.month, day.day, hour)
end
