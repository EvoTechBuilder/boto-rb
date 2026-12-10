# frozen_string_literal: true

# A stretch of time. Touching at one end is not an overlap, so back-to-back bookings are allowed.
class Domain::Interval < Data.define(:starts_at, :ends_at)
  def overlap?(other) = starts_at < other.ends_at && other.starts_at < ends_at
end
