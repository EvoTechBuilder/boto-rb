# frozen_string_literal: true

require "test_helper"

module Boto
  module ManagementUi
    module Monitor
      class Queries
        class BrowserViewTest < Minitest::Test
          NOW = Time.utc(2026, 12, 1, 14, 0, 10)
          MINUTE = Time.utc(2026, 12, 1, 14, 0)
          PERIOD = Period.parse("1h")

          def test_routes_sum_the_views_and_take_the_p75_of_each_vital
            view = page_row("/pedidos/:id", "views", 60)
            lcp = page_row("/pedidos/:id", "LCP", 80)
            routes = view_of([view, lcp])["routes"]

            assert_equal [["/pedidos/:id", 60]], routes.map { |route| [route["route"], route["views"]] }
            assert_in_delta 280.0, routes.first["vitals"]["LCP"]["p75"], 1e-9
            assert_equal "good", routes.first["vitals"]["LCP"]["rating"]
            assert_nil routes.first["vitals"]["INP"]["p75"]
          end

          def test_routes_are_sorted_by_views
            rows = [page_row("/a", "views", 10), page_row("/b", "views", 30), page_row("/c", "views", 30)]

            assert_equal %w[/b /c /a], view_of(rows)["routes"].map { |route| route["route"] }
          end

          def test_summary_has_the_rate_and_the_error_fraction
            rows = [page_row("/a", "views", 60), page_row("/a", "LCP", 80)]
            summary = view_of(rows, errors: [{ "count" => 3 }])["summary"]

            assert_equal 60, summary["views"]
            assert_in_delta 60 / 3600.0, summary["views_per_second"], 1e-9
            assert_in_delta 0.05, summary["error_rate"], 1e-9
            assert_equal %w[LCP INP CLS], summary["vitals"].keys
          end

          def test_the_error_fraction_is_at_most_one
            rows = [page_row("/a", "views", 2)]

            assert_in_delta(1.0, view_of(rows, errors: [{ "count" => 5 }])["summary"]["error_rate"])
          end

          def test_without_views_there_is_no_error_fraction
            assert_nil view_of([])["summary"]["error_rate"]
          end

          def test_cls_is_read_from_its_raw_buckets
            rows = [page_row("/a", "views", 10), page_row("/a", "CLS", 80, buckets: ([0] * 3) + [80] + ([0] * 11))]

            # All 80 values sit in the 0.05..0.075 bucket: the p75 is 0.05 + 0.75 * 0.025, not divided.
            assert_in_delta 0.06875, view_of(rows)["routes"].first["vitals"]["CLS"]["p75"], 1e-12
          end

          def test_a_single_inp_of_140_ms_is_good_and_a_single_cls_of_014_needs_improvement
            rows = [page_row("/a", "INP", 1, buckets: bucket_at(1)), page_row("/a", "CLS", 1, buckets: bucket_at(6))]
            vitals = view_of(rows)["routes"].first["vitals"]

            assert_equal "good", vitals["INP"]["rating"]
            assert_equal "needs_improvement", vitals["CLS"]["rating"]
          end

          def test_charts_have_one_point_per_step_with_the_views_and_the_vitals
            rows = [page_row("/a", "views", 60), page_row("/a", "LCP", 80)]
            charts = view_of(rows)["charts"]

            assert_equal 60, charts["step"]
            assert_equal 60, charts["views"].size
            point = charts["views"].find { |item| item["at"] == "2026-12-01T14:00:00Z" }
            assert_in_delta 1.0, point["per_second"], 1e-9
            assert_in_delta 280.0, charts["lcp"].find { |item| item["at"] == "2026-12-01T14:00:00Z" }["p75"], 1e-9
            assert_nil charts["inp"].first["p75"]
          end

          private

          # Buckets with one value at `index`.
          def bucket_at(index)
            Array.new(BatchSchema::BUCKET_COUNT, 0).tap { |buckets| buckets[index] = 1 }
          end

          def view_of(rows, errors: [])
            from, to = PERIOD.window(NOW)
            BrowserView.new(period: PERIOD, from: from, to: to, rows: rows, errors: errors).call
          end

          def page_row(route, metric, count, buckets: BatchFixture.buckets)
            { "minute" => MINUTE, "kind" => "page", "route" => route, "metric" => metric, "count" => count,
              "sum" => 0, "buckets" => buckets }
          end
        end
      end
    end
  end
end
