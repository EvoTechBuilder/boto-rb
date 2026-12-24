# frozen_string_literal: true

module Boto
  module Jobs
    class Cron
      # One field of a cron expression, turned into the sorted values it allows.
      class Field
        class Malformed < StandardError; end

        NUMBER = /\A\d+\z/
        NAME = /[A-Za-z@]/

        def self.parse(text, range)
          raise Malformed, "names and @ shortcuts are not supported: #{text.inspect}" if text.match?(NAME)

          text.split(",", -1).flat_map { |term| term_values(term, range) }.uniq.sort.freeze
        end

        def self.term_values(term, range)
          raise Malformed, "empty value" if term.empty?

          base, step_text = term.split("/", 2)
          ranged = base == "*" || base.include?("-")
          raise Malformed, "a step needs * or a range: #{term.inspect}" if step_text && !ranged

          first, last = span(base, range)
          (first..last).step(step_text ? step_number(step_text) : 1).to_a
        end

        def self.span(base, range)
          return range.minmax if base == "*"

          low, dash, high = base.partition("-")
          first = number(low, range)
          last = dash.empty? ? first : number(high, range)
          raise Malformed, "reversed range: #{base.inspect}" if first > last

          [first, last]
        end

        def self.number(text, range)
          raise Malformed, "#{text.inspect} is not a number" unless NUMBER.match?(text)

          value = text.to_i
          raise Malformed, "#{value} is outside #{range.min}-#{range.max}" unless range.cover?(value)

          value
        end

        def self.step_number(text)
          value = text.to_i
          return value if NUMBER.match?(text) && value.positive?

          raise Malformed, "the step must be a positive number: #{text.inspect}"
        end

        private_class_method :term_values, :span, :number, :step_number
      end
    end
  end
end
