# frozen_string_literal: true

module Boto
  module Telemetry
    module Metrics
      # Counts durations (in seconds) in fixed buckets. Recording allocates nothing.
      class Histogram
        BOUNDARIES = [0.005, 0.01, 0.025, 0.05, 0.075, 0.1, 0.25, 0.5, 0.75, 1, 2.5, 5, 7.5, 10].freeze

        attr_reader :count, :sum, :buckets

        # boundaries: the upper limits of the buckets, ascending; one more bucket holds everything above the last.
        def initialize(boundaries = BOUNDARIES)
          @boundaries = boundaries
          @count = 0
          @sum = 0.0
          @buckets = Array.new(boundaries.size + 1, 0)
        end

        def record(seconds)
          @count += 1
          @sum += seconds
          @buckets[bucket_index(seconds)] += 1
        end

        def empty?
          @count.zero?
        end

        # Zeroes in place: the arrays are reused, so a drain does not reallocate them.
        def reset
          @count = 0
          @sum = 0.0
          @buckets.fill(0)
        end

        def to_h
          { count: @count, sum: @sum, buckets: @buckets.dup }
        end

        # Copies the totals and subtracts the copy instead of zeroing, so a record that lands between the two
        # steps (the sender thread drains while requests keep recording) stays for the next batch.
        def take
          snapshot = to_h
          @count -= snapshot[:count]
          @sum -= snapshot[:sum]
          snapshot[:buckets].each_with_index { |value, index| @buckets[index] -= value }
          snapshot
        end

        private

        # The last bucket takes everything above the highest boundary.
        def bucket_index(seconds)
          @boundaries.bsearch_index { |limit| limit >= seconds } || @boundaries.size
        end
      end
    end
  end
end
