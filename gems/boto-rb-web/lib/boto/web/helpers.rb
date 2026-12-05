# frozen_string_literal: true

require "bigdecimal"

module Boto
  module Web
    # Display helpers for templates. The browser's helpers.js mirrors these rules: keep them in step.
    module Helpers
      module_function

      # Rounds half up, groups thousands with "." and writes the decimals with ",".
      def number(value, precision: 0)
        text = BigDecimal(value.to_s).round(precision, half: :up).to_s("F")
        sign = text.start_with?("-") ? "-" : ""
        whole, fraction = text.delete("-").split(".")
        grouped = whole.reverse.scan(/\d{1,3}/).join(".").reverse
        return "#{sign}#{grouped}" if precision.zero?

        "#{sign}#{grouped},#{fraction.to_s.ljust(precision, "0")}"
      end

      def currency(value) = "R$ #{number(value, precision: 2)}"

      def pluralize(count, word) = "#{count} #{count == 1 ? word : "#{word}s"}"

      def truncate(text, length: 30)
        text.length > length ? "#{text[0, length - 3]}..." : text
      end
    end
  end
end
