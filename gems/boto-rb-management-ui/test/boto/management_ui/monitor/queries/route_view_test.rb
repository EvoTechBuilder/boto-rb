# frozen_string_literal: true

require "test_helper"

module Boto
  module ManagementUi
    module Monitor
      class Queries
        class RouteViewTest < Minitest::Test
          NOW = Time.utc(2026, 12, 3, 12, 0, 0)

          def test_routes_are_grouped_sorted_by_requests_and_flagged_for_n_plus_one
            rows = [route_row("GET", "/a", 2), route_row("GET", "/a", 3), route_row("POST", "/b", 1)]
            view = RouteView.new(period: Period.parse("1h"), now: NOW, flagged: [["POST", "/b"]])

            assert_equal [["GET", "/a", 5, false], ["POST", "/b", 1, true]],
                         view.call(rows).map { |entry| entry.values_at("verb", "route", "requests", "n_plus_one") }
          end

          def test_a_row_without_route_goes_last
            rows = [route_row(nil, nil, 9), route_row("GET", "/a", 1)]
            entries = RouteView.new(period: Period.parse("1h"), now: NOW, flagged: []).call(rows)

            assert_equal ["/a", nil], entries.map { |entry| entry["route"] }
          end

          private

          def route_row(verb, route, count)
            { "verb" => verb, "route" => route, "count" => count, "sum" => 0.1, "status" => 200,
              "buckets" => Array.new(BatchSchema::BUCKET_COUNT, 0), "minute" => Period.minute_floor(NOW) }
          end
        end
      end
    end
  end
end
