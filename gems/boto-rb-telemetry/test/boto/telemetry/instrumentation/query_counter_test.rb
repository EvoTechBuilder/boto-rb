# frozen_string_literal: true

require "test_helper"
require "support/telemetry_test_support"

class QueryCounterTest < Minitest::Test
  include TelemetryTestSupport

  QueryCounter = Boto::Telemetry::Instrumentation::QueryCounter

  def setup
    @env = {}
  end

  # The main fiber keeps its storage between tests, so each one ends with nothing counting.
  def teardown
    QueryCounter.finish(@env, nil)
  end

  def test_nothing_counts_before_a_request_starts
    refute_predicate QueryCounter, :running?
  end

  def test_counts_each_shape_and_finish_returns_them
    previous = QueryCounter.start(@env)
    assert_predicate QueryCounter, :running?
    2.times { QueryCounter.count("SELECT ?") }
    QueryCounter.count("SELECT * FROM users")

    assert_equal({ "SELECT ?" => 2, "SELECT * FROM users" => 1 }, QueryCounter.finish(@env, previous))
    refute_predicate QueryCounter, :running?
  end

  def test_a_request_without_statements_finishes_with_nil
    previous = QueryCounter.start(@env)

    assert_nil QueryCounter.finish(@env, previous)
  end

  # concurrently runs each lambda in a child fiber, which inherits the storage before the first statement.
  def test_statements_of_child_fibers_count_for_the_request
    previous = QueryCounter.start(@env)
    Fiber.new { 3.times { QueryCounter.count("SELECT ?") } }.resume
    Fiber.new { QueryCounter.count("SELECT ?") }.resume

    assert_equal({ "SELECT ?" => 4 }, QueryCounter.finish(@env, previous))
  end

  def test_a_request_inside_another_one_gives_the_outer_counter_back
    outer_previous = QueryCounter.start(@env)
    QueryCounter.count("SELECT outer")
    inner_env = {}
    inner_previous = QueryCounter.start(inner_env)
    QueryCounter.count("SELECT inner")
    QueryCounter.finish(inner_env, inner_previous)
    QueryCounter.count("SELECT outer")

    assert_equal({ "SELECT outer" => 2 }, QueryCounter.finish(@env, outer_previous))
  end

  def test_starting_and_finishing_without_statements_allocates_nothing
    3.times { cycle } # YJIT compiles on the first runs and allocates
    # A per-call allocation would count thousands here; a handful come from the measurement itself.
    assert_operator allocations_during { 1000.times { cycle } }, :<, 10
  end

  private

  def cycle
    previous = QueryCounter.start(@env)
    QueryCounter.finish(@env, previous)
  end
end
