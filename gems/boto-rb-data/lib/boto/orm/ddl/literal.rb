# frozen_string_literal: true

require "bigdecimal"
require "date"

module Boto
  module Orm
    class Ddl
      # DDL takes no binds, so a DEFAULT is written into the SQL: only values with one plain literal pass.
      module Literal
        QUOTE = "'"
        ESCAPED_QUOTE = "''"
        DATE_FORMAT = "%Y-%m-%d"
        TIME_FORMAT = "%Y-%m-%d %H:%M:%S.%6N"

        def self.sql(value, booleans:)
          case value
          when nil then "NULL"
          when true, false then booleans.fetch(value)
          when Integer then value.to_s
          when Float then finite_float(value)
          when BigDecimal then value.to_s("F")
          when String then quoted(value.gsub(QUOTE, ESCAPED_QUOTE))
          when Time then quoted(value.getutc.strftime(TIME_FORMAT))
          when Date then date_literal(value)
          when RawDefault then value.sql
          else unsupported(value)
          end
        end

        def self.finite_float(value)
          value.finite? ? value.to_s : unsupported(value)
        end

        # DateTime is a Date too, but its time would be lost: it is refused.
        def self.date_literal(value)
          value.instance_of?(Date) ? quoted(value.strftime(DATE_FORMAT)) : unsupported(value)
        end

        def self.quoted(text)
          "#{QUOTE}#{text}#{QUOTE}"
        end

        def self.unsupported(value)
          raise ArgumentError,
                "default must be nil, a Boolean, a number, a String, a Date or a Time, got #{value.inspect}"
        end

        private_class_method :finite_float, :date_literal, :quoted, :unsupported
      end
    end
  end
end
