# frozen_string_literal: true

require "test_helper"

module Boto
  module ManagementUi
    module Monitor
      class PercentileTest < Minitest::Test
        def test_without_data_there_is_no_percentile
          assert_nil Percentile.from_buckets(buckets, 0.5)
        end

        def test_everything_in_one_bucket_is_interpolated_inside_it
          data = buckets(3 => 100)

          assert_in_delta 0.0375, Percentile.from_buckets(data, 0.5), 1e-9
          assert_in_delta 0.05, Percentile.from_buckets(data, 1.0), 1e-9
        end

        def test_half_in_each_of_two_buckets
          data = buckets(2 => 50, 5 => 50)

          assert_in_delta 0.025, Percentile.from_buckets(data, 0.5), 1e-9
          assert_in_delta 0.0875, Percentile.from_buckets(data, 0.75), 1e-9
        end

        def test_the_overflow_bucket_answers_the_last_bound
          data = buckets(14 => 7)

          assert_in_delta(10.0, Percentile.from_buckets(data, 0.5))
          assert_in_delta(10.0, Percentile.from_buckets(data, 0.99))
        end

        def test_the_bounds_can_be_given_and_the_overflow_answers_their_last
          bounds = (1..14).map(&:to_f)

          assert_in_delta 1.5, Percentile.from_buckets(buckets(1 => 100), 0.5, bounds: bounds), 1e-9
          assert_in_delta(14.0, Percentile.from_buckets(buckets(14 => 7), 0.5, bounds: bounds))
        end

        private

        def buckets(counts = {})
          Array.new(BatchSchema::BUCKET_COUNT, 0).tap do |list|
            counts.each { |index, count| list[index] = count }
          end
        end
      end
    end
  end
end
