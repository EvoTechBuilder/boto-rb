# frozen_string_literal: true

require "bigdecimal"
require "date"
require "time"

module Boto
  module Types
    # Pure coercion functions. Each returns the coerced value, or nil when the input does not fit.
    # nil is a safe failure marker because no supported type coerces to nil.
    module Coercion
      INTEGER_FORMAT = /\A-?\d+\z/
      DECIMAL_FORMAT = /\A-?\d+(\.\d+)?\z/
      DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/
      TIME_FORMAT = /\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})\z/
      # Offset optional: without one the time is read in the zone in use. Seconds optional too, as in the
      # examples of the time zone proposal.
      ZERO_BYTE = "0".ord
      UTC_DESIGNATOR = "Z"
      UTC_OFFSET = "+00:00"
      LOCAL_TIME_FORMAT = /\A(?<year>\d{4})-(?<month>\d{2})-(?<day>\d{2})T(?<hour>\d{2}):(?<minute>\d{2})
                           (?::(?<second>\d{2}(?:\.\d+)?))?(?<offset>Z|[+-]\d{2}:\d{2})?\z/x

      module_function

      def string(value)
        value if value.is_a?(String)
      end

      def integer(value)
        case value
        when Integer then value
        when String then value.to_i if INTEGER_FORMAT.match?(value)
        end
      end

      def float(value)
        case value
        when Integer, Float then value.to_f
        when String then Float(value, exception: false)
        end
      end

      # Float goes through to_s so 0.1 becomes 0.1 and not its binary expansion.
      def decimal(value)
        case value
        when BigDecimal then value if value.finite?
        when Integer then BigDecimal(value)
        when Float then BigDecimal(value.to_s) if value.finite?
        when String then BigDecimal(value) if DECIMAL_FORMAT.match?(value)
        end
      end

      def boolean(value)
        Boto::Boolean.coerce(value)
      rescue ArgumentError
        nil
      end

      def date(value)
        case value
        when Date then value
        when String then Date.iso8601(value) if DATE_FORMAT.match?(value)
        end
      rescue ArgumentError
        nil
      end

      def uuid(value)
        Boto::Uuid.coerce(value)
      end

      def json(value)
        Boto::Json.coerce(value)
      end

      def attachment(value)
        value if value.is_a?(Boto::Attachment)
      end

      # Time.iso8601 accepts a missing offset (local time), so the zone is checked by the pattern first.
      def time(value)
        case value
        when Time then value
        when String then Time.iso8601(value) if TIME_FORMAT.match?(value)
        end
      rescue ArgumentError
        nil
      end

      # Zoned strings keep their instant; a string without an offset is a wall-clock time in the zone in use.
      def local_time(value)
        zone = Boto::TimeZone.current
        case value
        when Time then zone.at(value)
        when String then local_time_from_string(value, zone)
        end
      end

      def local_time_from_string(value, zone)
        parse_local_time(value, zone)
      rescue Boto::TimeZone::InvalidTime
        raise Invalid.single("must be a valid time in #{zone.name}")
      rescue ArgumentError
        nil
      end

      # Apart from the rescue above: on Ruby head, a return inside a method with a rescue allocates an object.
      def parse_local_time(value, zone)
        return full_time(value, zone) if TIME_FORMAT.match?(value)

        match = LOCAL_TIME_FORMAT.match(value)
        return unless match
        return wall_clock(match, zone) unless match[:offset]

        time = zoned_time(match)
        zone.at(time) if time
      end

      # Each part is read once: a MatchData lookup allocates the String.
      def wall_clock(match, zone)
        year = match[:year].to_i
        month = match[:month].to_i
        day = match[:day].to_i
        return unless Date.valid_date?(year, month, day)

        zone.local(year, month, day, match[:hour].to_i, match[:minute].to_i, seconds(match[:second]))
      end

      # A fraction keeps its digits as a Rational; whole seconds stay an Integer.
      def seconds(text)
        return 0 unless text

        text.include?(".") ? text.to_r : text.to_i
      end

      # The common shape (seconds and offset) goes through Time.iso8601, the cheapest parse. Time.iso8601 rolls an
      # impossible day over (02-30 becomes 03-02), so the day it read is compared with the written one, by bytes.
      def full_time(value, zone)
        time = Time.iso8601(value)
        zone.at(time) if time.day == ((value.getbyte(8) - ZERO_BYTE) * 10) + value.getbyte(9) - ZERO_BYTE
      rescue ArgumentError
        nil
      end

      # An offset without seconds ("10:00-03:00"), which Time.iso8601 refuses; Time.new takes the offset as written.
      def zoned_time(match)
        year = match[:year].to_i
        month = match[:month].to_i
        day = match[:day].to_i
        return unless Date.valid_date?(year, month, day)

        offset = match[:offset].sub(UTC_DESIGNATOR, UTC_OFFSET)
        Time.new(year, month, day, match[:hour].to_i, match[:minute].to_i, seconds(match[:second]), offset)
      end
    end
  end
end
