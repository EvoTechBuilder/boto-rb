# frozen_string_literal: true

require "test_helper"
require "json"
require "rack/mock"
require "set"

# The batch the real :telemetry agent builds from browser events must pass the gateway's schema. Each gem tests its
# own side; this test holds the two sides to one contract (a decimal sum once slipped between them).
class BrowserBatchContractTest < Minitest::Test
  TRACE = { id: "4bf92f3577b34da6a3ce929d0e0e4736", span: "00f067aa0ba902b7", start: 1_730_000_000_000 }.freeze
  # One post per route: the agent drains them into one batch.
  POSTS = {
    "/pedidos/:id" => [
      { t: "view" }, { t: "vital", name: "LCP", value: 1820 }, { t: "vital", name: "CLS", value: 0.14 },
      { t: "vital", name: "INP", value: 140 },
      { t: "call", ref: "pedidos", op: "UsersShow", status: 200, ms: 62, trace: TRACE },
      { t: "error", kind: "TypeError", message: "boom", source: "assets/index.js:1:48211", stack: "at x",
        unhandled: false }
    ],
    "/painel/alertas" => [{ t: "view" }, { t: "vital", name: "LCP", value: 4100 }]
  }.freeze
  SERVICE = "painel"
  PERIOD = "1h"

  def setup
    skip "boto-rb-telemetry is not in the bundle" unless Boto::Gateway::BrowserTelemetry.available?
  end

  def test_a_browser_batch_of_the_agent_passes_the_schema
    validated = validated_batch

    assert_equal %w[CLS INP LCP views], validated["pages"].map { _1["metric"] }.uniq.sort
    assert_equal ["UsersShow"], validated["browser_calls"].map { _1["operation"] }
    assert_equal ["TypeError"], validated["browser_errors"].map { _1["class"] }
    assert_includes validated["traces"].flat_map { |trace| trace["spans"].map { _1["kind"] } }, "fetch"
  end

  def test_the_pages_json_of_the_batch_has_the_official_ratings
    clock = Struct.new(:now).new(Time.now.utc)
    store = Boto::Gateway::Monitor::MemoryStore.new(clock: clock)
    store.ingest(validated_batch, received_at: clock.now)
    routes = Boto::Gateway::Monitor::Queries.new(store: store, clock: clock)
                                            .pages(service: SERVICE, period: PERIOD)["routes"]
                                            .to_h { |route| [route["route"], route["vitals"]] }

    cls = routes.fetch("/pedidos/:id").fetch("CLS")
    assert_operator cls["p75"], :>, 0.1
    assert_operator cls["p75"], :<, 0.25
    assert_equal "needs_improvement", cls["rating"]

    inp = routes.fetch("/pedidos/:id").fetch("INP")
    assert_operator inp["p75"], :>=, 100
    assert_operator inp["p75"], :<=, 200
    assert_equal "good", inp["rating"]

    lcp = routes.fetch("/painel/alertas").fetch("LCP")
    assert_operator lcp["p75"], :>, 4000
    assert_equal "poor", lcp["rating"]
  end

  def test_the_timing_bounds_of_the_gateway_are_the_agent_ones
    assert_equal Boto::Telemetry::Browser::Collector::VITAL_BOUNDS,
                 Boto::Gateway::Monitor::Queries::Vitals::VITAL_BOUNDS
  end

  private

  def validated_batch
    Boto::Gateway::Monitor::BatchSchema.validate(JSON.parse(JSON.generate(browser_batch)))
  end

  def browser_batch
    batches = []
    agent = build_agent(->(batch) { batches << batch })
    agent.start
    rum = receiver(agent)
    POSTS.each { |route, events| rum.call(rum_env(route, events)) }
    agent.flush
    agent.stop
    batches.find { _1[:pages]&.any? }
  end

  def build_agent(transport)
    Boto::Telemetry::Agent.new(
      service: SERVICE, routes: [], sampler: Boto::Telemetry::Sampler.new(sample: 0.0, slow: 0.5),
      delivery: Boto::Telemetry::Destination.new(env: {}, env_name: "development", transport:).build,
      project_dir: "", boto_version: Boto::VERSION, pool: Boto::Telemetry::DatabasePool.new(nil), browser_routes: 200
    )
  end

  def receiver(agent)
    Boto::Telemetry::Browser::Receiver.new(
      collector: agent.browser, operations: Set["pedidos.UsersShow"], filter: Boto::Telemetry::Filter.new,
      client_ip: Boto::ClientIp.new, limiter: Boto::Telemetry::Browser::RateWindow.new(limit: 60, period: 60)
    )
  end

  def rum_env(route, events)
    body = JSON.generate(v: 1, route: route, browser: "Mozilla/5.0 Chrome/131.0.0.0", events: events)
    Rack::MockRequest.env_for("/painel/_boto/rum", method: "POST", input: body, "CONTENT_TYPE" => "text/plain",
                                                   "HTTP_SEC_FETCH_SITE" => "same-origin")
  end
end
