# frozen_string_literal: true

module Boto
  module Jobs
    # A schedule the job cannot take; raised when the job is declared, never while it runs.
    class InvalidSchedule < Error; end
  end
end
