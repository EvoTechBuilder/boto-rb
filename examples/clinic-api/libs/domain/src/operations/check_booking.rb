# frozen_string_literal: true

class Domain::CheckBooking < Boto::Operation
  MIN_NOTICE = 2 * 60 * 60 # seconds

  def call
    input => { starts_at:, ends_at:, busy:, now: }
    requested = Domain::Interval.new(starts_at:, ends_at:)
    return failure(:conflict, "time already booked") if busy.any? { |slot| requested.overlap?(slot) }
    return failure(:too_soon, "booking needs #{MIN_NOTICE / 3600} hours of notice") if starts_at < now + MIN_NOTICE

    success(requested)
  end
end
