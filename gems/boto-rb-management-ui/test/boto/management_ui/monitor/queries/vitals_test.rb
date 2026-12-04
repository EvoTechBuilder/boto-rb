# frozen_string_literal: true

require "test_helper"

module Boto
  module ManagementUi
    module Monitor
      class Queries
        class VitalsTest < Minitest::Test
          def test_ratings_change_at_the_official_limits
            assert_equal %w[good needs_improvement needs_improvement poor],
                         [2500, 2500.1, 4000, 4000.1].map { |value| Vitals.rating("LCP", value) }
            assert_equal %w[good needs_improvement], [0.1, 0.25].map { |value| Vitals.rating("CLS", value) }
          end

          def test_a_missing_value_has_no_rating
            assert_nil Vitals.rating("INP", nil)
          end

          def test_timings_are_milliseconds_and_cls_is_the_score_as_it_is
            assert_in_delta 1500.0, Vitals.value("LCP", 1.5), 1e-9
            assert_in_delta 0.14, Vitals.value("CLS", 0.14), 1e-9
          end

          def test_a_single_inp_of_140_ms_is_good
            entry = Vitals.entry("INP", single_value(1))

            assert_operator entry["p75"], :>=, 100
            assert_operator entry["p75"], :<=, 200
            assert_equal "good", entry["rating"]
          end

          def test_a_single_lcp_of_4100_ms_is_poor
            entry = Vitals.entry("LCP", single_value(11))

            assert_in_delta 4750.0, entry["p75"], 1e-9
            assert_equal "poor", entry["rating"]
          end

          def test_a_single_cls_of_014_needs_improvement
            entry = Vitals.entry("CLS", single_value(6))

            assert_operator entry["p75"], :>, 0.1
            assert_operator entry["p75"], :<, 0.25
            assert_equal "needs_improvement", entry["rating"]
          end

          def test_the_timing_bounds_hold_every_official_limit
            limits = [2500, 4000, 200, 500, 1800, 3000, 800, 1800].map { |ms| ms / 1000.0 }

            assert_empty limits - Vitals.bounds("LCP")
          end

          def test_the_cls_bounds_hold_its_limits_and_a_single_014_reads_close_to_it
            assert_empty [0.1, 0.25] - Vitals.bounds("CLS")
            assert_in_delta 0.14, Vitals.entry("CLS", single_value(6))["p75"], 0.01
          end

          def test_the_entry_is_the_p75_of_the_buckets_with_its_rating
            entry = Vitals.entry("LCP", { "buckets" => BatchFixture.buckets })

            assert_in_delta 280.0, entry["p75"], 1e-9
            assert_equal "good", entry["rating"]
          end

          def test_an_empty_point_has_no_p75_or_rating
            assert_equal({ "p75" => nil, "rating" => nil }, Vitals.entry("FCP", Points.empty))
          end

          private

          # A point with one value in the bucket at `index`.
          def single_value(index)
            { "buckets" => Array.new(BatchSchema::BUCKET_COUNT, 0).tap { |buckets| buckets[index] = 1 } }
          end
        end
      end
    end
  end
end
