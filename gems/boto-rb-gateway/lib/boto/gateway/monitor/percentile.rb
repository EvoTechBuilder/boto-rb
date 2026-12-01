# frozen_string_literal: true

module Boto
  module Gateway
    module Monitor
      # Quantiles estimated from the latency buckets of a series: linear inside the bucket where the rank falls.
      module Percentile
        # Upper bounds in seconds; the bucket after the last one holds everything above it.
        BOUNDS = [0.005, 0.01, 0.025, 0.05, 0.075, 0.1, 0.25, 0.5, 0.75, 1, 2.5, 5, 7.5, 10].freeze
        OVERFLOW_VALUE = BOUNDS.last

        module_function

        # Returns nil without data. The overflow bucket cannot be interpolated, so it answers the last bound.
        def from_buckets(buckets, quantile)
          total = buckets.sum
          return nil if total.zero?

          rank = quantile * total
          seen = 0
          buckets.each_with_index do |count, index|
            seen += count
            next if count.zero? || seen < rank

            return value_in(index, (rank - (seen - count)) / count.to_f)
          end
          OVERFLOW_VALUE
        end

        def value_in(index, fraction)
          return OVERFLOW_VALUE if index == BOUNDS.size

          lower = index.zero? ? 0.0 : BOUNDS[index - 1]
          lower + fraction * (BOUNDS[index] - lower)
        end
      end
    end
  end
end
