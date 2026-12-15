# frozen_string_literal: true

require "test_helper"
require "json"

class BatchTest < Minitest::Test
  Batch = Boto::Telemetry::Delivery::Batch
  Collector = Boto::Telemetry::Metrics::Collector
  Errors = Boto::Telemetry::Metrics::Errors
  NPlusOnes = Boto::Telemetry::Instrumentation::NPlusOnes
  Runtime = Boto::Telemetry::Metrics::Runtime
  Trace = Boto::Telemetry::Tracing::Trace
  TraceBuffer = Boto::Telemetry::Tracing::TraceBuffer

  STARTED = Time.utc(2026, 12, 1, 12, 0, 0)
  KEYS = %w[version service instance process boto started_at from to routes operations in_flight errors n_plus_ones
            traces runtime].freeze

  def test_builds_the_batch_with_every_source
    collector = Collector.new(routes: [%w[GET /orders/:id OrdersShow]])
    collector.record_request("GET", "/orders/:id", 200, 0.02)
    collector.record_operation("Pedidos::Orders::Create", "success", 0.5)
    errors = Errors.new(project_dir: "/app", clock: -> { STARTED })
    errors.record(raised(RuntimeError, "boom"), verb: "POST", route: "/orders", trace_id: "4bf9")
    groups = NPlusOnes.new(clock: -> { STARTED })
    3.times { groups.record(verb: "GET", route: "/orders/:id", sql: "SELECT ?", repeats: 6, trace_id: "4bf9") }
    traces = TraceBuffer.new
    traces.push(finished_trace.to_h)

    batch = parsed(build_batch(collector:, errors:, n_plus_ones: groups, traces:).build)

    assert_equal KEYS, batch.keys
    assert_equal [1, "pedidos", "pedidos-1", 4211, "0.27.0"],
                 batch.values_at("version", "service", "instance", "process", "boto")
    assert_equal ["2026-12-01T12:00:00Z", "2026-12-01T12:00:00Z", "2026-12-01T12:00:10Z"],
                 batch.values_at("started_at", "from", "to")
    assert_equal %w[GET /orders/:id 200 1],
                 batch["routes"].first.values_at("verb", "route", "status", "count").map(&:to_s)
    assert_equal "OrdersShow", batch["routes"].first["operation"]
    assert_equal "Pedidos::Orders::Create", batch["operations"].first["name"]
    assert_equal 0, batch["in_flight"]
    assert_equal %w[RuntimeError 4bf9], batch["errors"].first.values_at("class", "trace_id")
    assert_equal ["GET /orders/:id|SELECT ?", 3], batch["n_plus_ones"].first.values_at("fingerprint", "count")
    assert_equal({ "kind" => "sql", "name" => "SELECT ?", "start" => 0.25, "duration" => 0.5 },
                 batch["traces"].first["spans"].first)
    # The first Runtime read only stores the base of the CPU and GC deltas, so both are zero here.
    assert_equal [0.0, 0, { "size" => 20, "in_use" => 8 }], batch["runtime"].values_at("cpu", "gc_count", "pool")
  end

  def test_from_is_the_to_of_the_previous_batch
    times = [STARTED + 10, STARTED + 20]
    batch = build_batch(clock: -> { times.shift })

    first = parsed(batch.build)
    second = parsed(batch.build)

    assert_equal first["to"], second["from"]
    assert_equal "2026-12-01T12:00:20Z", second["to"]
  end

  def test_dropped_counts_traces_errors_and_groups_since_the_last_batch
    errors = Errors.new(project_dir: "/app", clock: -> { STARTED }, limit: 1)
    errors.record(raised(RuntimeError, "a"), verb: "GET", route: nil, trace_id: nil)
    errors.record(raised(KeyError, "b"), verb: "GET", route: nil, trace_id: nil)
    groups = NPlusOnes.new(clock: -> { STARTED }, limit: 1)
    2.times { |i| groups.record(verb: "GET", route: "/x", sql: "SELECT #{i}", repeats: 5, trace_id: nil) }
    traces = TraceBuffer.new(limit: 1)
    2.times { traces.push(finished_trace.to_h) }
    batch = build_batch(errors:, n_plus_ones: groups, traces:)

    assert_equal 3, parsed(batch.build)["runtime"]["dropped"]
    assert_equal 0, parsed(batch.build)["runtime"]["dropped"]
  end

  def test_json_round_trip_keeps_the_keys
    batch = JSON.parse(JSON.generate(build_batch.build))

    assert_equal KEYS, batch.keys
    assert_equal 1, batch["version"]
  end

  def test_streams_key_comes_only_with_a_stream_observer
    streams = Boto::Telemetry::Metrics::Streams.new
    streams.opened("/ticks", resumed: false)

    with = parsed(build_batch(streams:).build)

    assert_equal 1, with["streams"]["open"]
    assert_equal ["/ticks", 1], with["streams"]["routes"].first.values_at("route", "opened")
    refute_includes parsed(build_batch.build).keys, "streams"
  end

  def test_browser_keys_come_only_with_a_browser_collector_and_its_refusals_are_dropped
    browser = Boto::Telemetry::Browser::Collector.new(routes: 5, traces: TraceBuffer.new, clock: -> { STARTED })
    browser.record(Boto::Telemetry::Browser::Payload.new(route: "/a", browser: "Chrome 131", events: [Boto::Telemetry::Browser::Payload::View.new]))
    browser.count_dropped

    with = batch_with(browser:)
    without = batch_with

    assert_equal [{ route: "/a", metric: "views", count: 1, sum: 0, buckets: Array.new(15, 0) }], with[:pages]
    assert_equal [[], []], [with[:browser_calls], with[:browser_errors]]
    assert_equal 1, with[:runtime][:dropped]
    refute_includes without.keys, :pages
    refute_includes without.keys, :browser_calls
  end

  private

  def build_batch(collector: Collector.new(routes: []), traces: TraceBuffer.new,
                  errors: Errors.new(project_dir: "/app", clock: -> { STARTED }),
                  n_plus_ones: NPlusOnes.new(clock: -> { STARTED }), clock: -> { STARTED + 10 }, streams: nil)
    Batch.new(
      service: "pedidos", instance: "pedidos-1", process: 4211, boto_version: "0.27.0", started_at: STARTED,
      collector:, traces:, errors:, n_plus_ones:, runtime: runtime, clock:, streams:
    )
  end

  def runtime
    Runtime.new(
      cgroup_root: "/nonexistent", proc_root: "/nonexistent", ps: ->(_pid) {}, cpu_clock: -> { 1.5 },
      gc: -> { 7 }, pool: -> { { size: 20, in_use: 8 } }
    )
  end

  def finished_trace
    trace = Trace.new(trace_id: "4bf9", parent_id: nil, verb: "POST", path: "/orders", started_at: STARTED,
                      clock: -> { 0.0 })
    trace.add_span("sql", "SELECT ?", 0.25, 0.75)
    trace.finish(route: "/orders", status: 201, duration: 0.5, reason: "slow")
    trace
  end

  def raised(klass, message)
    raise klass, message
  rescue StandardError => e
    e
  end

  def batch_with(browser: nil)
    Batch.new(service: "painel", process: 1, boto_version: "0.27.0", started_at: STARTED,
              collector: Collector.new(routes: []), traces: TraceBuffer.new,
              errors: Errors.new(project_dir: "/app", clock: -> { STARTED }),
              n_plus_ones: NPlusOnes.new(clock: -> { STARTED }), runtime: Runtime.new(pool: -> {}),
              browser:, instance: "host", clock: -> { STARTED + 10 }).build
  end

  def parsed(batch)
    JSON.parse(JSON.generate(batch))
  end
end
