# frozen_string_literal: true

require "test_helper"

class ErrorsTest < Minitest::Test
  Errors = Boto::Telemetry::Metrics::Errors

  PROJECT = "/srv/app/apps/pedidos"
  CLOCK = -> { Time.utc(2026, 12, 1, 14, 0, 0) }

  class ConnectionError < StandardError; end

  def test_same_error_at_the_same_place_adds_up
    errors = new_errors
    2.times do
      errors.record(raised_at("operations/orders/create.rb:18"), verb: "POST", route: "/orders", trace_id: "t1")
    end
    entries = errors.drain

    assert_equal 1, entries.size
    assert_equal 2, entries.first[:count]
  end

  def test_different_line_in_the_project_is_a_different_group
    errors = new_errors
    errors.record(raised_at("operations/orders/create.rb:18"), verb: "POST", route: "/orders", trace_id: nil)
    errors.record(raised_at("operations/orders/create.rb:40"), verb: "POST", route: "/orders", trace_id: nil)

    assert_equal 2, errors.drain.size
  end

  def test_project_paths_are_relative_and_location_has_no_in_suffix
    errors = new_errors
    errors.record(raised_at("operations/orders/create.rb:18"), verb: "POST", route: "/orders", trace_id: "abc")
    entry = errors.drain.first

    assert_equal "ErrorsTest::ConnectionError@operations/orders/create.rb:18", entry[:fingerprint]
    assert_equal "operations/orders/create.rb:18", entry[:location]
    assert_equal "operations/orders/create.rb:18:in 'Orders#create'", entry[:backtrace].first
    assert_equal "abc", entry[:trace_id]
  end

  def test_gem_lines_stay_absolute_and_are_not_used_as_location
    errors = new_errors
    errors.record(error_with(["/gems/sequel/db.rb:9:in 'x'", "#{PROJECT}/endpoints/show.rb:3:in 'call'"]),
                  verb: "GET", route: "/x/:id", trace_id: nil)
    entry = errors.drain.first

    assert_equal "RuntimeError@endpoints/show.rb:3", entry[:fingerprint]
    assert_equal "/gems/sequel/db.rb:9:in 'x'", entry[:backtrace].first
  end

  def test_without_project_lines_the_first_line_is_the_location
    errors = new_errors
    errors.record(error_with(["/gems/sequel/db.rb:9:in 'x'"]), verb: "GET", route: nil, trace_id: nil)

    assert_equal "RuntimeError@/gems/sequel/db.rb:9", errors.drain.first[:fingerprint]
  end

  def test_message_is_cut_to_the_limit
    errors = new_errors
    errors.record(RuntimeError.new("x" * 600), verb: "GET", route: nil, trace_id: nil)

    assert_equal Errors::MAX_MESSAGE, errors.drain.first[:message].length
  end

  def test_backtrace_is_cut_to_the_limit
    errors = new_errors
    errors.record(error_with(Array.new(40) { |i| "#{PROJECT}/x.rb:#{i + 1}" }), verb: "GET", route: nil, trace_id: nil)

    assert_equal Errors::MAX_BACKTRACE, errors.drain.first[:backtrace].size
  end

  def test_groups_past_the_limit_are_dropped_and_counted
    errors = Errors.new(project_dir: PROJECT, clock: CLOCK, limit: 2)
    3.times { |i| errors.record(raised_at("x.rb:#{i + 1}"), verb: "GET", route: nil, trace_id: nil) }

    assert_equal 1, errors.dropped
    assert_equal 2, errors.drain.size
  end

  def test_existing_group_keeps_counting_after_the_limit
    errors = Errors.new(project_dir: PROJECT, clock: CLOCK, limit: 1)
    errors.record(raised_at("x.rb:1"), verb: "GET", route: nil, trace_id: nil)
    errors.record(raised_at("x.rb:2"), verb: "GET", route: nil, trace_id: nil)
    errors.record(raised_at("x.rb:1"), verb: "GET", route: nil, trace_id: nil)

    assert_equal 2, errors.drain.first[:count]
  end

  def test_timestamps_come_from_the_wall_clock_in_utc
    errors = new_errors
    errors.record(raised_at("x.rb:1"), verb: "GET", route: nil, trace_id: nil)
    entry = errors.drain.first

    assert_equal "2026-12-01T14:00:00Z", entry[:first_at]
    assert_equal "2026-12-01T14:00:00Z", entry[:last_at]
  end

  def test_error_without_trace_keeps_the_trace_of_the_group
    errors = new_errors
    errors.record(raised_at("x.rb:1"), verb: "GET", route: "/x", trace_id: "t1")
    errors.record(raised_at("x.rb:1"), verb: "GET", route: "/x")

    assert_equal "t1", errors.drain.first[:trace_id]
  end

  def test_trace_is_optional_and_a_new_group_starts_without_one
    errors = new_errors
    errors.record(raised_at("x.rb:1"), verb: "GET", route: "/x")

    assert_nil errors.drain.first[:trace_id]
  end

  def test_drain_returns_the_batch_and_starts_empty
    errors = new_errors
    errors.record(raised_at("x.rb:1"), verb: "GET", route: "/x", trace_id: nil)

    assert_equal 1, errors.drain.size
    assert_empty errors.drain
  end

  private

  def new_errors
    Errors.new(project_dir: PROJECT, clock: CLOCK)
  end

  def error_with(backtrace)
    RuntimeError.new("boom").tap { |error| error.set_backtrace(backtrace) }
  end

  # An error raised from a project line (path relative to the project), with a gem line below it.
  def raised_at(path)
    error = ConnectionError.new("connection refused")
    error.set_backtrace(["#{PROJECT}/#{path}:in 'Orders#create'", "/gems/sequel/db.rb:9:in 'x'"])
    error
  end
end
