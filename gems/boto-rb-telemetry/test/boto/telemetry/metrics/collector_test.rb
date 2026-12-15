# frozen_string_literal: true

require "test_helper"
require "support/telemetry_test_support"

class CollectorTest < Minitest::Test
  include TelemetryTestSupport

  ROUTES = [["GET", "/orders/:id"], ["POST", "/orders"]].freeze

  def setup
    @collector = Boto::Telemetry::Metrics::Collector.new(routes: ROUTES)
  end

  def test_head_of_a_get_route_keeps_the_route
    @collector.record_request("HEAD", "/orders/:id", 200, 0.001)

    assert_equal [["HEAD", "/orders/:id"]], @collector.drain[:routes].map { [it[:verb], it[:route]] }
  end

  def test_route_series_carry_the_operation_of_their_endpoint
    collector = Boto::Telemetry::Metrics::Collector.new(routes: [["GET", "/orders/:id", "OrdersShow"],
                                                                 ["POST", "/orders", "OrdersCreate"]])
    collector.record_request("GET", "/orders/:id", 200, 0.01)
    collector.record_request("HEAD", "/orders/:id", 200, 0.01)
    collector.record_request("POST", "/orders", 201, 0.3)
    collector.record_request("GET", "/nowhere", 404, 0.01)

    assert_equal ["OrdersShow", "OrdersShow", "OrdersCreate", nil], collector.drain[:routes].map { it[:operation] }
  end

  def test_drain_on_a_fresh_collector_is_empty
    assert_equal({ routes: [], operations: [], in_flight: 0 }, @collector.drain)
  end

  def test_request_series_are_split_by_verb_route_and_status
    @collector.record_request("GET", "/orders/:id", 200, 0.01)
    @collector.record_request("GET", "/orders/:id", 404, 0.02)
    @collector.record_request("POST", "/orders", 201, 0.3)

    rows = @collector.drain[:routes]

    assert_equal %w[GET GET POST], rows.map { |row| row[:verb] }
    assert_equal [200, 404, 201], rows.map { |row| row[:status] }
    assert_equal ["/orders/:id", "/orders/:id", "/orders"], rows.map { |row| row[:route] }
    assert_equal [1, 1, 1], rows.map { |row| row[:count] }
  end

  def test_unmatched_route_goes_to_the_no_route_series_of_the_verb
    @collector.record_request("GET", nil, 404, 0.01)
    @collector.record_request("GET", "/unknown", 404, 0.01)

    rows = @collector.drain[:routes]

    assert_equal [nil], rows.map { |row| row[:route] }.uniq
    assert_equal ["GET"], rows.map { |row| row[:verb] }.uniq
    assert_equal 2, rows.first[:count]
  end

  def test_no_route_series_exists_for_verbs_without_declared_routes
    @collector.record_request("DELETE", nil, 405, 0.001)

    assert_equal [{ verb: "DELETE", route: nil, status: 405, operation: nil, count: 1, sum: 0.001,
                    buckets: Array.new(15, 0).tap { |b| b[0] = 1 } }],
                 @collector.drain[:routes]
  end

  def test_unknown_verb_goes_to_other_method
    @collector.record_request("PROPFIND", "/orders", 207, 0.001)

    assert_equal ["_OTHER"], @collector.drain[:routes].map { |row| row[:verb] }
  end

  def test_declared_route_with_unknown_verb_is_recorded_under_other_method
    collector = Boto::Telemetry::Metrics::Collector.new(routes: [["PROPFIND", "/files"]])
    collector.record_request("PROPFIND", "/files", 207, 0.001)

    assert_equal [{ verb: "_OTHER", route: "/files", status: 207, operation: nil, count: 1, sum: 0.001,
                    buckets: Array.new(15, 0).tap { |b| b[0] = 1 } }],
                 collector.drain[:routes]
  end

  def test_operations_are_split_by_name_and_result
    @collector.record_operation("Pedidos::Orders::Create", "success", 0.5)
    @collector.record_operation("Pedidos::Orders::Create", "failure", 0.1)
    @collector.record_operation("Pedidos::Orders::Create", "success", 0.5)

    rows = @collector.drain[:operations]

    assert_equal [["Pedidos::Orders::Create", "success", 2], ["Pedidos::Orders::Create", "failure", 1]],
                 rows.map { |row| [row[:name], row[:result], row[:count]] }
  end

  def test_in_flight_counts_started_and_finished_requests
    @collector.request_started
    @collector.request_started
    @collector.request_finished

    assert_equal 1, @collector.in_flight
    assert_equal 1, @collector.drain[:in_flight]
  end

  def test_drain_returns_only_deltas_and_zeroes_the_series
    @collector.record_request("GET", "/orders/:id", 200, 0.01)
    first = @collector.drain
    second = @collector.drain

    assert_equal 1, first[:routes].first[:count]
    assert_equal [], second[:routes]
    assert_equal [], second[:operations]
  end

  def test_series_recorded_after_a_drain_show_up_in_the_next_one
    @collector.record_request("GET", "/orders/:id", 200, 0.01)
    @collector.drain
    @collector.record_request("GET", "/orders/:id", 200, 0.02)
    @collector.record_operation("Pedidos::Orders::Show", "success", 0.02)

    drained = @collector.drain

    assert_equal 1, drained[:routes].first[:count]
    assert_in_delta 0.02, drained[:routes].first[:sum]
    assert_equal 1, drained[:operations].first[:count]
  end

  def test_record_request_does_not_allocate_after_the_first_call
    @collector.record_request("GET", "/orders/:id", 200, 0.01)
    3.times { allocations_during { nil } } # the first measurements allocate a little on their own

    allocated = allocations_during { 1000.times { @collector.record_request("GET", "/orders/:id", 200, 0.01) } }

    assert_equal 0, allocated
  end
end
