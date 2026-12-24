# frozen_string_literal: true

module Boto
  module Jobs
    # A five-field cron expression (minute, hour, day of month, month, day of week), read as classic cron reads it.
    class Cron
      FIELDS = { minute: 0..59, hour: 0..23, day_of_month: 1..31, month: 1..12, day_of_week: 0..7 }.freeze
      # February has 29 days here, so a leap day still counts as possible.
      LONGEST_MONTHS = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31].freeze
      WEEK_LENGTH = 7 # 0 and 7 are both Sunday

      attr_reader :expression, :times

      def self.parse(expression)
        parts = expression.to_s.split
        text = parts.join(" ")
        raise_field_count(text, parts.size) unless parts.size == FIELDS.size

        named = FIELDS.keys.zip(parts).to_h
        values = named.to_h { |name, part| [name, field_values(text, name, part)] }
        cron = new(text, values, star: named.transform_values { |part| part == "*" })
        raise InvalidSchedule, "cron #{text.inspect} never occurs" if cron.never_occurs?

        cron
      end

      def self.raise_field_count(text, count)
        raise InvalidSchedule, "cron #{text.inspect} has #{count} fields, expected #{FIELDS.size}"
      end

      def self.field_values(text, name, part)
        Field.parse(part, FIELDS.fetch(name))
      rescue Field::Malformed => e
        raise InvalidSchedule, "cron #{text.inspect}, #{name} field: #{e.message}"
      end

      private_class_method :raise_field_count, :field_values

      def initialize(expression, values, star:)
        @expression = expression
        @days = values.fetch(:day_of_month)
        @months = values.fetch(:month)
        @weekdays = values.fetch(:day_of_week).map { |day| day % WEEK_LENGTH }.uniq.sort.freeze
        @day_restricted = !star.fetch(:day_of_month)
        @weekday_restricted = !star.fetch(:day_of_week)
        @times = values.fetch(:hour).product(values.fetch(:minute)).map(&:freeze).freeze
        freeze
      end

      def matches_date?(date)
        return false unless @months.include?(date.month)
        return either_day?(date) if @day_restricted && @weekday_restricted

        @days.include?(date.mday) && @weekdays.include?(date.wday)
      end

      def never_occurs?
        return false if @weekday_restricted

        @months.none? { |month| @days.any? { |day| day <= LONGEST_MONTHS[month - 1] } }
      end

      private

      # Classic cron: when both day fields are restricted, either one matching is enough.
      def either_day?(date)
        @days.include?(date.mday) || @weekdays.include?(date.wday)
      end
    end
  end
end
