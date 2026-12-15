# frozen_string_literal: true

module Boto
  class TimeZone
    # Levantado no boot quando outra gem do bundle já define Time.zone.
    class ConflictError < StandardError; end
  end
end
