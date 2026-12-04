# frozen_string_literal: true

require "time"

module Boto
  module ManagementUi
    module Monitor
      class MemoryStore
        # Whether a stored ISO 8601 time is older than the window's cutoff.
        module Staleness
          module_function

          def stale?(time, cutoff)
            Time.iso8601(time) < cutoff
          end
        end
      end
    end
  end
end
