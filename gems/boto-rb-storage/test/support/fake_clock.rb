# frozen_string_literal: true

# A clock the test moves by hand. SignedUrl and FileServer only ask it for now.
class FakeClock
  attr_reader :now

  def initialize(now)
    @now = now
  end

  def advance(seconds)
    @now += seconds
  end
end
