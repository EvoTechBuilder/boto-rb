# frozen_string_literal: true

require "test_helper"
require "json"

# The stream batch the real :telemetry agent builds must pass the gateway's schema and reach the stream query. Each
# gem tests its own side; this test holds the two sides to one contract, as the browser batch contract does.
class StreamsBatchContractTest < Minitest::Test
  SERVICE = "pedidos"
  PERIOD = "1h"

  def setup
    require "boto/telemetry"
  rescue LoadError
    skip "boto-rb-telemetry is not in the bundle"
  end

  def test_a_streams_batch_of_the_agent_passes_the_schema_and_reaches_the_query
    streams = observed_streams
    clock = Struct.new(:now).new(Time.now.utc)
    store = Boto::ManagementUi::Monitor::MemoryStore.new(clock: clock)
    store.ingest(validated_batch(streams), received_at: clock.now)

    result = Boto::ManagementUi::Monitor::Queries.new(store: store, clock: clock).streams(service: SERVICE,
                                                                                          period: PERIOD)
    route = result["routes"].find { |entry| entry["route"] == "/ticks" }
    assert_equal 1, result["open"]
    assert_equal [2, 1, 14], route.values_at("opened", "resumed", "events_sent")
    assert_equal [1, 0], route["rejected"].values_at("draining", "pubsub")
    assert_equal 1, route["closed"]["end"]
    assert_equal 1, route["duration"]["count"]
  end

  def test_a_stream_error_without_trace_passes_the_schema_and_reaches_the_errors_query
    streams = Boto::Telemetry::Metrics::Streams.new
    clock = Struct.new(:now).new(Time.now.utc)
    store = Boto::ManagementUi::Monitor::MemoryStore.new(clock: clock)
    store.ingest(validated_batch(streams) { streams.failed("/ticks", stream_failure) }, received_at: clock.now)

    error = Boto::ManagementUi::Monitor::Queries.new(store: store, clock: clock)
                                                .errors(service: SERVICE, period: PERIOD)["errors"].first
    assert_equal ["RuntimeError", "GET", "/ticks", nil], error.values_at("class", "verb", "route", "trace_id")
  end

  private

  def stream_failure
    RuntimeError.new("socket reset").tap { it.set_backtrace(["/srv/app/src/feed.rb:9:in 'each'"]) }
  end

  # Two streams opened and one closed in the batch: one is still open when the agent drains.
  def observed_streams
    streams = Boto::Telemetry::Metrics::Streams.new
    streams.opened("/ticks", resumed: false)
    streams.opened("/ticks", resumed: true)
    14.times { streams.event_sent("/ticks") }
    streams.rejected("/ticks", :draining)
    streams.closed("/ticks", :end, 0.52)
    streams
  end

  # The block runs once the agent is up, as a stream failing in a live app does.
  def validated_batch(streams)
    batches = []
    agent = build_agent(->(batch) { batches << batch }, streams)
    agent.start
    yield if block_given?
    agent.flush
    agent.stop
    Boto::ManagementUi::Monitor::BatchSchema.validate(JSON.parse(JSON.generate(batches.find { it.key?(:streams) })))
  end

  def build_agent(transport, streams)
    Boto::Telemetry::Agent.new(
      service: SERVICE, routes: [], sampler: Boto::Telemetry::Tracing::Sampler.new(sample: 0.0, slow: 0.5),
      delivery: Boto::Telemetry::Delivery::Destination.new(env: {}, env_name: "development", transport:).build,
      project_dir: "", boto_version: Boto::VERSION, pool: Boto::Telemetry::Metrics::DatabasePool.new(nil),
      streams: streams
    )
  end
end
