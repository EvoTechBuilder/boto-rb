# frozen_string_literal: true

require "date"

module Boto
  module Jobs
    # When a job runs: a cron expression or a daily "HH:MM", read in the application's time zone.
    class Schedule
      AT_FORMAT = /\A([01]\d|2[0-3]):([0-5]\d)\z/
      # Eight years reach the next leap day, across 2100 too; a search past this horizon gives nil.
      SEARCH_DAYS = 8 * 366
      # A daylight saving jump skips an hour in practice; three hours leaves room for the odd zone.
      GAP_SEARCH_MINUTES = 180

      attr_reader :cron, :zone

      def self.build(zone:, at: nil, cron: nil)
        raise InvalidSchedule, "give exactly one of at: or cron:" unless [at, cron].one?(&:nil?)

        new(Cron.parse(cron || daily_expression(at)), zone)
      end

      def self.daily_expression(at)
        match = AT_FORMAT.match(at.to_s)
        raise InvalidSchedule, "at: #{at.inspect} must be HH:MM with two digits" unless match

        "#{match[2].to_i} #{match[1].to_i} * * *"
      end

      private_class_method :daily_expression

      def initialize(cron, zone)
        @cron = cron
        @zone = zone
        freeze
      end

      def expression = cron.expression

      def next_after(time)
        search(zone.at(time).to_date, 1) { |date| times_on(date).find { |at| at > time } }
      end

      def last_before(time)
        search(zone.at(time).to_date, -1) { |date| times_on(date, reverse: true).find { |at| at <= time } }
      end

      private

      def search(start, step)
        date = start
        SEARCH_DAYS.times do
          if cron.matches_date?(date)
            found = yield(date)
            return found if found
          end
          date += step
        end
        nil
      end

      def times_on(date, reverse: false)
        pairs = reverse ? cron.times.reverse_each : cron.times.each
        pairs.lazy.filter_map { |hour, minute| occurrence_on(date, hour, minute) }
      end

      def occurrence_on(date, hour, minute)
        wall = Time.utc(date.year, date.month, date.day, hour, minute)
        local_instant(wall) || first_valid_after_gap(wall)
      end

      # A wall-clock time inside a spring-forward gap runs at the first valid minute after it.
      def first_valid_after_gap(wall)
        (1..GAP_SEARCH_MINUTES).lazy.filter_map { |step| local_instant(wall + (step * 60)) }.first
      end

      def local_instant(wall)
        zone.local(wall.year, wall.month, wall.day, wall.hour, wall.min)
      rescue Boto::TimeZone::InvalidTime
        nil
      end
    end
  end
end
