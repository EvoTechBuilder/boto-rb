# frozen_string_literal: true

require "bigdecimal"
require "date"
require "json"

module Boto
  module Orm
    # Turns the values the drivers return into the Ruby types of the logical column, and the Ruby values into binds.
    # The decoders are built once here; the adapters call them per row without creating anything.
    module Decoder
      TYPES = %i[integer string text boolean decimal float date time datetime json].freeze
      TIME_FORMAT = "%Y-%m-%d %H:%M:%S.%6N"

      BOOLEAN = ->(value) { value != 0 }
      DECIMAL = ->(value) { BigDecimal(value.to_s) }
      FLOAT = ->(value) { value.to_f }
      DATE = ->(value) { Date.iso8601(value) }
      TIME = ->(value) { Temporal.parse_time(value) }
      JSON_TEXT = ->(value) { JSON.parse(value) }

      # SQLite stores everything as text or number, so every logical type needs a decoder but integer, string and text.
      SQLITE_DECODERS = {
        boolean: BOOLEAN, decimal: DECIMAL, float: FLOAT, date: DATE,
        time: TIME, datetime: TIME, json: JSON_TEXT
      }.freeze

      # PostgreSQL's type map already gives Integer, BigDecimal, Date, UTC Time (see Adapters::Postgres::TypeMaps) and Hash.
      POSTGRES_DECODERS = {}.freeze

      DECODERS = { sqlite: SQLITE_DECODERS, postgres: POSTGRES_DECODERS }.freeze

      def self.for(type, dialect_name)
        raise ArgumentError, "unknown type #{type.inspect}, use one of: #{TYPES.join(', ')}" unless TYPES.include?(type)

        DECODERS.fetch(dialect_name) { raise ArgumentError, "unknown dialect #{dialect_name.inspect}" }.fetch(type, nil)
      end

      # The TIME lambda reads text with no zone as UTC; with a write zone, the text without one is that zone's clock.
      def self.time_decoder(zone)
        return TIME if zone.nil?

        ->(value) { Temporal.parse_time(value, zone) }
      end

      # The zone is the adapter's write zone (any object Time accepts); nil writes UTC, as it always did.
      def self.encode(value, zone = nil)
        case value
        when Time then format_time(value, zone)
        when Date then value.iso8601
        when BigDecimal then value.to_s("F")
        when true then 1
        when false then 0
        when Hash, Array then JSON.generate(value)
        else value
        end
      end

      def self.format_time(value, zone)
        return value.getutc.strftime(TIME_FORMAT) if zone.nil?

        value.getlocal(zone).strftime(TIME_FORMAT)
      end
      private_class_method :format_time
    end
  end
end
