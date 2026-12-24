# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class Queries
        # The instances seen within stale_after, and the runtime rows of the minutes around now that belong to them.
        class LiveInstances
          # Seconds before the current minute read for the current state (latest minute and gc rates).
          CURRENT_LOOKBACK = 120
          SECONDS_PER_MINUTE = 60

          def initialize(store:, clock:, stale_after:)
            @store = store
            @clock = clock
            @stale_after = stale_after
          end

          def of(service)
            only(@store.instances(service))
          end

          # The oldest last_seen (or photo time) still live: the rule of the live instances, shared with the jobs.
          def cutoff = @clock.now - @stale_after

          def only(infos)
            infos.select { |info| info["last_seen"] >= cutoff }
          end

          def runtime(service, live)
            from, to = window
            names = live.map { |info| info["instance"] }
            @store.runtime_series(service:, from:, to:).select { |row| names.include?(row["instance"]) }
          end

          private

          def window
            minute = Period.minute_floor(@clock.now)
            [Time.at(minute - CURRENT_LOOKBACK).utc, Time.at(minute + SECONDS_PER_MINUTE).utc]
          end
        end
      end
    end
  end
end
