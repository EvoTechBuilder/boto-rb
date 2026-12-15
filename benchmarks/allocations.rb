# frozen_string_literal: true

require "rack"
require "rack/builder"
require_relative "support/scenarios"
require_relative "support/report"

# Allocations per request, counted in-process with GC.stat around each app.call.
module BenchAllocations
  REQUEST_COUNT = 2_000
  # The :telemetry sampler draws from Kernel's generator: a fixed seed makes the sampled traces, and so the count, repeat.
  SEED = 1
  WARMUP_COUNT = 200
  HEADERS = ["framework", "scenario", "allocations/request"].freeze

  # IO scenarios are left out: their time is sleep, and without a fiber scheduler it would block the count.
  def self.measure_all
    BenchScenarios.matrix(only: BenchScenarios.method(:measures_allocations?)) do |framework, scenario|
      measure(framework, scenario)
    end
  end

  def self.measure(framework, scenario)
    app = load_app(BenchScenarios.app_path(framework, scenario))
    page = page_body(app, scenario)
    srand(SEED)
    warm_up(app, scenario, page)
    envs = build_envs(scenario, REQUEST_COUNT, offset: WARMUP_COUNT, page: page)
    total = envs.sum { |env| allocations_for(app, env) }
    (total.to_f / envs.size).round(2)
  end

  def self.load_app(path)
    Rack::Builder.parse_file(path)
  end

  # The page the scenario's request needs (the cart snapshot), read once before any envs are built.
  def self.page_body(app, scenario)
    request = BenchScenarios.page_request(scenario)
    request && read_body(app.call(Rack::MockRequest.env_for(request.path, request.rack_env)))
  end

  def self.warm_up(app, scenario, page)
    build_envs(scenario, WARMUP_COUNT, offset: 0, page: page).each { |env| consume(app.call(env)) }
  end

  def self.build_envs(scenario, count, offset:, page: nil)
    Array.new(count) do |index|
      request = BenchScenarios.request_for(scenario, path: BenchScenarios.path_for(scenario, offset + index),
                                                     page: page)
      Rack::MockRequest.env_for(request.path, request.rack_env.merge(method: request.verb, input: request.body.to_s))
    end
  end

  def self.read_body(response)
    _status, _headers, body = response
    text = +""
    body.each { text << it }
    body.close if body.respond_to?(:close)
    text
  end

  def self.allocations_for(app, env)
    before = allocated_objects
    consume(app.call(env))
    allocated_objects - before
  end

  def self.allocated_objects = GC.stat(:total_allocated_objects)

  def self.consume(response)
    _status, _headers, body = response
    body.each {}
    body.close if body.respond_to?(:close)
  end

  def self.print_table(results)
    rows = results.flat_map do |framework, scenarios|
      scenarios.map { |scenario, value| [framework, scenario, value.to_s] }
    end
    puts BenchReport.format_rows([HEADERS, *rows])
  end
end

if __FILE__ == $PROGRAM_NAME
  BenchScenarios.warn_skipped
  BenchAllocations.print_table(BenchAllocations.measure_all)
end
