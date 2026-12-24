# frozen_string_literal: true

# A clock that stands still until advanced, with the interface of Boto::Jobs::DatabaseClock: sql for a statement, now
# for the Integer seconds.
class FixedClock
  attr_reader :seconds

  def initialize(seconds)
    @seconds = seconds
  end

  def sql = seconds.to_s

  def now = seconds

  def advance(by)
    @seconds += by
  end
end
