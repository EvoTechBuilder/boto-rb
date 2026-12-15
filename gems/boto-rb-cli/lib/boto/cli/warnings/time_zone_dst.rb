# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # A time_zone without database: stores the local clock, so the repeated hour when daylight saving time ends
      # cannot be told apart in the database. Only the zones with transitions in the next two years are reported.
      # Only warns; nothing here fails.
      class TimeZoneDst
        HORIZON = 2 * 365 * 86_400 # seconds: how far ahead the zone's rules are looked at
        MESSAGE = 'Botofile: time_zone "%<zone>s" has daylight saving time and no database:; the repeated hour ' \
                  'when it ends cannot be told apart in the database (use time_zone "%<zone>s", database: "UTC")'

        def initialize(time_zone:, database_time_zone:, clock: Time)
          @time_zone = time_zone
          @database_time_zone = database_time_zone
          @clock = clock
        end

        def warnings
          return [] unless @time_zone && @database_time_zone.nil? && daylight_saving_ahead?

          [format(MESSAGE, zone: @time_zone)]
        end

        private

        def daylight_saving_ahead?
          now = @clock.now
          !Boto::TimeZone.find(@time_zone).tzinfo.transitions_up_to(now + HORIZON, now).empty?
        end
      end
    end
  end
end
