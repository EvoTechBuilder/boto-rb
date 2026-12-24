# frozen_string_literal: true

require "rack/mock"

module TelemetryTestSupport
  # Stands in for a delivery: the test takes the batch when it asks, so no background thread runs.
  class ManualDelivery
    attr_reader :batches

    def initialize
      @batches = []
    end

    def start(on_actions: nil, &build_batch)
      @build_batch = build_batch
      @on_actions = on_actions
      self
    end

    def stop = nil

    def flush = @batches << @build_batch.call

    def last = @batches.last
  end

  def build_agent(routes: [["GET", "/users/:id"]], sample: 0, slow: 60, all: false, delivery: ManualDelivery.new,
                  service: "pedidos", outbound: nil,
                  n_plus_one: Boto::Telemetry::Instrumentation::NPlusOnes::DEFAULT_THRESHOLD)
    sampler = Boto::Telemetry::Tracing::Sampler.new(sample:, slow:, all:)
    Boto::Telemetry::Agent.new(service:, routes:, sampler:, delivery:, project_dir: "/apps/#{service}",
                               boto_version: "0.27.0", pool: -> {}, outbound:, n_plus_one:)
  end

  # Objects allocated by the block, with the GC paused so a collection cannot hide some of them.
  def allocations_during
    GC.disable
    before = GC.stat(:total_allocated_objects)
    yield
    GC.stat(:total_allocated_objects) - before
  ensure
    GC.enable
  end

  def request_env(path = "/users/42", method: "GET", headers: {})
    Rack::MockRequest.env_for(path, method:).merge(headers)
  end

  # An app that answers like the core does: the matched route, and the error it turned into a 500.
  def answering(status = 200, route: "/users/:id", error: nil)
    lambda do |env|
      env["boto.route"] = route if route
      env["boto.error"] = error if error
      [status, {}, ["ok"]]
    end
  end

  def routes_row(batch, route:, status:)
    batch[:routes].find { |row| row[:route] == route && row[:status] == status }
  end
end
