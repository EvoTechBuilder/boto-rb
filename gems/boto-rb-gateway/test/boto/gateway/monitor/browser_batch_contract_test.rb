# frozen_string_literal: true

require "test_helper"
require "json"
require "rack/mock"
require "set"

# The batch the real :telemetry agent builds from browser events must pass the gateway's schema. Each gem tests its
# own side; this test holds the two sides to one contract (a decimal sum once slipped between them).
class BrowserBatchContractTest < Minitest::Test
  BODY = JSON.generate(
    v: 1, route: "/pedidos/:id", browser: "Mozilla/5.0 Chrome/131.0.0.0",
    events: [
      { t: "view" },
      { t: "vital", name: "LCP", value: 1820 },
      { t: "vital", name: "CLS", value: 0.14 },
      { t: "call", ref: "pedidos", op: "UsersShow", status: 200, ms: 62,
        trace: { id: "4bf92f3577b34da6a3ce929d0e0e4736", span: "00f067aa0ba902b7", start: 1_730_000_000_000 } },
      { t: "error", kind: "TypeError", message: "boom", source: "assets/index.js:1:48211", stack: "at x",
        unhandled: false }
    ]
  )

  def setup
    skip "boto-rb-telemetry is not in the bundle" unless Boto::Gateway::BrowserTelemetry.available?
  end

  def test_a_browser_batch_of_the_agent_passes_the_schema
    validated = Boto::Gateway::Monitor::BatchSchema.validate(JSON.parse(JSON.generate(browser_batch)))

    assert_equal %w[CLS LCP views], validated["pages"].map { _1["metric"] }.sort
    assert_equal ["UsersShow"], validated["browser_calls"].map { _1["operation"] }
    assert_equal ["TypeError"], validated["browser_errors"].map { _1["class"] }
    assert_includes validated["traces"].flat_map { |trace| trace["spans"].map { _1["kind"] } }, "fetch"
  end

  private

  def browser_batch
    batches = []
    agent = build_agent(->(batch) { batches << batch })
    agent.start
    receiver(agent).call(rum_env)
    agent.flush
    agent.stop
    batches.find { _1[:pages]&.any? }
  end

  def build_agent(transport)
    Boto::Telemetry::Agent.new(
      service: "painel", routes: [], sampler: Boto::Telemetry::Sampler.new(sample: 0.0, slow: 0.5),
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

  def rum_env
    Rack::MockRequest.env_for("/painel/_boto/rum", method: "POST", input: BODY, "CONTENT_TYPE" => "text/plain",
                                                   "HTTP_SEC_FETCH_SITE" => "same-origin")
  end
end
