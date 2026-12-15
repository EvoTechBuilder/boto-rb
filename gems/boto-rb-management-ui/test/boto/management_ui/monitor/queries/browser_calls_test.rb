# frozen_string_literal: true

require "test_helper"

module Boto
  module ManagementUi
    module Monitor
      class Queries
        class BrowserCallsTest < Minitest::Test
          def test_calls_are_grouped_by_ref_and_operation_and_sorted_by_calls
            rows = [call_row("operation" => "ordersShow", "count" => 4),
                    call_row("operation" => "productsList", "count" => 9)]

            calls = BrowserCalls.new(rows).call

            assert_equal [["productsList", 9], ["ordersShow", 4]], calls.map { |call|
              [call["operation"], call["calls"]]
            }
          end

          def test_the_latency_comes_from_the_summed_buckets_in_seconds
            rows = [call_row("status" => 200), call_row("status" => 404)]

            call = BrowserCalls.new(rows).call.first
            assert_in_delta Percentile.from_buckets(BatchFixture.buckets, 0.95), call["p95"], 1e-9
            assert_equal %w[p50 p95 p99], call.slice("p50", "p95", "p99").keys
          end

          def test_the_error_rate_counts_no_response_and_server_errors
            rows = [call_row("status" => 200, "count" => 10), call_row("status" => 0, "count" => 2),
                    call_row("status" => 503, "count" => 3), call_row("status" => 404, "count" => 5)]

            assert_in_delta 5 / 20.0, BrowserCalls.new(rows).call.first["error_rate"], 1e-9
          end

          def test_service_p95_is_the_p95_of_the_route_series_of_the_same_operation
            routes = [route_row("status" => 200), route_row("status" => 500),
                      route_row("operation" => "productsList", "buckets" => ([0] * 14) + [1])]

            call = BrowserCalls.new([call_row], routes_by_ref: { "pedidos" => routes }).call.first

            expected = Percentile.from_buckets(BatchFixture.buckets.map { |bucket| bucket * 2 }, 0.95)
            assert_in_delta expected, call["service_p95"], 1e-9
          end

          def test_service_p95_leaves_the_head_requests_out
            routes = [route_row, route_row("verb" => "HEAD", "buckets" => ([0] * 14) + [50])]

            call = BrowserCalls.new([call_row], routes_by_ref: { "pedidos" => routes }).call.first

            assert_in_delta Percentile.from_buckets(BatchFixture.buckets, 0.95), call["service_p95"], 1e-9
          end

          def test_service_p95_is_null_without_route_series_of_the_operation
            other_operation = [route_row("operation" => "productsList")]

            assert_nil BrowserCalls.new([call_row]).call.first["service_p95"]
            assert_nil BrowserCalls.new([call_row],
                                        routes_by_ref: { "pedidos" => other_operation }).call.first["service_p95"]
            assert_nil BrowserCalls.new([call_row], routes_by_ref: { "outro" => [route_row] }).call.first["service_p95"]
          end

          private

          def call_row(changes = {})
            { "minute" => Time.utc(2026, 12, 1, 14), "kind" => "browser_call", "ref" => "pedidos",
              "operation" => "ordersShow", "status" => 200, "count" => 12, "sum" => 1840,
              "buckets" => BatchFixture.buckets }.merge(changes)
          end

          def route_row(changes = {})
            { "minute" => Time.utc(2026, 12, 1, 14), "kind" => "routes", "verb" => "GET", "route" => "/orders/:id",
              "operation" => "ordersShow", "status" => 200, "count" => 12, "sum" => 1.8,
              "buckets" => BatchFixture.buckets }.merge(changes)
          end
        end
      end
    end
  end
end
