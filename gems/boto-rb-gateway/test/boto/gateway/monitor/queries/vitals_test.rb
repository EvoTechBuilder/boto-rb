# frozen_string_literal: true

require "test_helper"

module Boto
  module Gateway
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

          def test_timings_are_milliseconds_and_cls_is_divided_by_its_scale
            assert_in_delta 1500.0, Vitals.value("LCP", 1.5), 1e-9
            assert_in_delta 0.1, Vitals.value("CLS", 100), 1e-9
          end

          def test_the_entry_is_the_p75_of_the_buckets_with_its_rating
            entry = Vitals.entry("LCP", { "buckets" => BatchFixture.buckets })

            assert_in_delta 22.0, entry["p75"], 1e-9
            assert_equal "good", entry["rating"]
          end

          def test_an_empty_point_has_no_p75_or_rating
            assert_equal({ "p75" => nil, "rating" => nil }, Vitals.entry("FCP", Points.empty))
          end
        end
      end
    end
  end
end
