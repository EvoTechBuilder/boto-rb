# frozen_string_literal: true

require "test_helper"

class NPlusOnesTest < Minitest::Test
  NPlusOnes = Boto::Telemetry::Instrumentation::NPlusOnes
  CLOCK = -> { Time.utc(2026, 12, 1, 14, 0, 0) }
  SQL = "SELECT * FROM products WHERE id = ?"

  def test_same_route_and_statement_adds_up
    groups = new_groups
    groups.record(verb: "GET", route: "/orders", sql: SQL, repeats: 12, trace_id: "t1")
    groups.record(verb: "GET", route: "/orders", sql: SQL, repeats: 7, trace_id: "t2")

    batch = groups.drain

    assert_equal 1, batch.size
    group = batch.first
    assert_equal 2, group[:count]
    assert_equal 12, group[:max_repeats]
    assert_equal "t2", group[:trace_id]
  end

  def test_fingerprint_is_the_verb_route_and_statement
    groups = new_groups
    groups.record(verb: "GET", route: "/orders", sql: SQL, repeats: 5, trace_id: "t1")
    group = groups.drain.first

    assert_equal "GET /orders|#{SQL}", group[:fingerprint]
    assert_equal ["GET", "/orders", SQL], group.values_at(:verb, :route, :sql)
  end

  def test_other_route_or_statement_is_another_group
    groups = new_groups
    groups.record(verb: "GET", route: "/orders", sql: SQL, repeats: 5, trace_id: nil)
    groups.record(verb: "GET", route: "/products", sql: SQL, repeats: 5, trace_id: nil)
    groups.record(verb: "GET", route: "/orders", sql: "SELECT 1", repeats: 5, trace_id: nil)

    assert_equal 3, groups.drain.size
  end

  def test_first_and_last_come_from_the_clock_in_utc
    groups = new_groups
    groups.record(verb: "GET", route: "/orders", sql: SQL, repeats: 5, trace_id: nil)
    group = groups.drain.first

    assert_equal "2026-12-01T14:00:00Z", group[:first_at]
    assert_equal "2026-12-01T14:00:00Z", group[:last_at]
  end

  def test_groups_past_the_limit_are_dropped_and_counted
    groups = NPlusOnes.new(clock: CLOCK, limit: 2)
    3.times { |i| groups.record(verb: "GET", route: "/x", sql: "SELECT #{i}", repeats: 5, trace_id: nil) }

    assert_equal 1, groups.dropped
    assert_equal 2, groups.drain.size
  end

  def test_the_default_limit_is_fifty_groups
    groups = new_groups
    51.times { |i| groups.record(verb: "GET", route: "/x", sql: "SELECT #{i}", repeats: 5, trace_id: nil) }

    assert_equal 50, groups.drain.size
  end

  def test_drain_returns_the_batch_and_starts_empty
    groups = new_groups
    groups.record(verb: "GET", route: "/orders", sql: SQL, repeats: 5, trace_id: nil)

    assert_equal 1, groups.drain.size
    assert_empty groups.drain
    assert_equal 0, groups.dropped
  end

  private

  def new_groups
    NPlusOnes.new(clock: CLOCK)
  end
end
