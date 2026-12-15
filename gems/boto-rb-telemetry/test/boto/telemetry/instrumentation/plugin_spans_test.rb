# frozen_string_literal: true

require "test_helper"

class PluginSpansTest < Minitest::Test
  # Moves only when the test says so, so the durations are exact.
  class FakeClock
    attr_accessor :now

    def initialize = @now = 0.0

    def call = @now
  end

  # Spends `before` seconds, calls the app, then spends `after` seconds (or raises after `before`).
  class Timed < Boto::Plugin
    scope :endpoint

    def initialize(clock:, before: 0.0, after: 0.0, fail: false, **)
      @clock = clock
      @before = before
      @after = after
      @fail = fail
      super(**)
    end

    def call(env, app)
      @clock.now += @before
      raise "denied" if @fail

      response = app.call(env)
      @clock.now += @after
      response
    end
  end

  OK = [200, {}, []].freeze

  def setup
    @clock = FakeClock.new
    @previous = Boto::Telemetry::Tracing::Current.set(nil)
    @trace = Boto::Telemetry::Tracing::Trace.new(trace_id: "a" * 32, parent_id: nil, verb: "GET", path: "/",
                                                 started_at: Time.now, clock: @clock)
    Boto::Telemetry::Tracing::Current.set(@trace)
  end

  def teardown
    Boto::Telemetry::Tracing::Current.set(@previous)
  end

  def timed(**) = Timed.new(env_name: "production", clock: @clock, **)

  def spending(seconds)
    lambda { |_env|
      @clock.now += seconds
      OK
    }
  end

  def wrapped(plugin, app)
    Boto::Telemetry::Instrumentation::PluginSpans.wrap(plugin, app, clock: @clock)
  end

  def plugin_spans = @trace.spans.select { |span| span.kind == "plugin" }

  def test_the_span_is_named_after_the_plugin
    wrapped(timed, spending(0.0)).call({})

    assert_equal [":timed"], plugin_spans.map(&:name)
  end

  def test_the_span_lasts_the_plugin_time_without_the_inner_chain
    wrapped(timed(before: 1.0), spending(5.0)).call({})

    assert_in_delta 1.0, plugin_spans.first.duration
  end

  def test_time_the_plugin_spends_after_its_inner_chain_still_counts
    wrapped(timed(before: 3.0, after: 2.0), spending(5.0)).call({})

    assert_in_delta 5.0, plugin_spans.first.duration
  end

  def test_the_span_starts_when_the_plugin_starts
    @clock.now = 10.0
    wrapped(timed(before: 1.0), spending(5.0)).call({})

    assert_in_delta 10.0, plugin_spans.first.start
  end

  def test_a_plugin_that_raises_still_gets_its_span_and_the_error_goes_up
    callable = wrapped(timed(before: 2.0, fail: true), spending(0.0))

    error = assert_raises(RuntimeError) { callable.call({}) }

    assert_equal "denied", error.message
    assert_in_delta 2.0, plugin_spans.first.duration
  end

  def test_the_response_of_the_app_comes_back_unchanged
    response = wrapped(timed, ->(_env) { OK }).call({})

    assert_same OK, response
  end

  def test_without_a_trace_nothing_is_recorded
    Boto::Telemetry::Tracing::Current.set(nil)
    wrapped(timed, spending(1.0)).call({})

    assert_empty @trace.spans
  end

  # Compared with the bare app: the counter and the loop allocate a little on their own, so the baseline absorbs it.
  def test_without_a_trace_the_request_allocates_nothing_beyond_the_app
    Boto::Telemetry::Tracing::Current.set(nil)
    app = ->(_env) { OK }
    callable = wrapped(timed, app)
    env = {}

    bare = -> { 1_000.times { app.call(env) } }
    wrapped_loop = -> { 1_000.times { callable.call(env) } }
    3.times { allocations_of(&bare) + allocations_of(&wrapped_loop) } # YJIT compiles on the first runs and allocates

    assert_operator allocations_of(&wrapped_loop), :<=, allocations_of(&bare)
  end

  # A Rack middleware: spends `before`, calls the next app, then spends `after`.
  class RackTimed
    def initialize(app, clock:, before: 0.0, after: 0.0)
      @app = app
      @clock = clock
      @before = before
      @after = after
    end

    def call(env)
      @clock.now += @before
      response = @app.call(env)
      @clock.now += @after
      response
    end
  end

  def rack(before: 0.0, after: 0.0)
    Boto::Plugin::RackMiddleware.new(env_name: "test", middleware: RackTimed,
                                     options: { clock: @clock, before: before, after: after })
  end

  def pausing_then(seconds)
    lambda { |_env|
      Fiber.yield
      @clock.now += seconds
      OK
    }
  end

  def test_the_rack_span_is_named_after_the_middleware_and_lasts_its_own_time
    wrapped(rack(before: 1.0), spending(5.0)).call({})

    assert_equal [RackTimed.name], plugin_spans.map(&:name)
    assert_in_delta 1.0, plugin_spans.first.duration
  end

  def test_without_a_trace_the_rack_middleware_runs_and_records_nothing
    Boto::Telemetry::Tracing::Current.set(nil)
    response = wrapped(rack(before: 1.0), spending(2.0)).call({})

    assert_same OK, response
    assert_in_delta 3.0, @clock.now
    assert_empty @trace.spans
  end

  def test_nested_rack_middlewares_each_keep_only_their_own_time
    wrapped(rack(before: 1.0, after: 1.0), wrapped(rack(before: 3.0), spending(4.0))).call({})

    # The inner span finishes first, so it is recorded first.
    assert_in_delta 3.0, plugin_spans[0].duration
    assert_in_delta 2.0, plugin_spans[1].duration
  end

  def test_concurrent_fibers_do_not_mix_their_rack_inner_time
    left = Fiber.new { wrapped(rack(after: 1.0), pausing_then(2.0)).call({}) }
    right = Fiber.new { wrapped(rack(before: 2.0), spending(3.0)).call({}) }

    left.resume
    right.resume
    assert_same OK, left.resume

    assert_equal [1.0, 2.0], plugin_spans.map(&:duration).sort
  end

  def allocations_of
    GC.disable
    before = GC.stat(:total_allocated_objects)
    yield
    GC.stat(:total_allocated_objects) - before
  ensure
    GC.enable
  end
end
