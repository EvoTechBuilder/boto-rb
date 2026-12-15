# frozen_string_literal: true

require "minitest/autorun"
require "rack"
require "rack/builder"
require_relative "../support/scenarios"

# Scenario lists depend on Redis being reachable and on the boto-rb-data folder. Tests pin the answers instead of
# probing a real server or the disk. Minitest 6 has no minitest/mock here, so the override is a singleton method
# restored in ensure.
module ScenarioStubs
  def with_redis(&) = with_availability(:redis_available?, true, &)

  def without_redis(&) = with_availability(:redis_available?, false, &)

  def with_data(&) = with_availability(:data_available?, true, &)

  def without_data(&) = with_availability(:data_available?, false, &)

  def with_postgres(&) = with_availability(:postgres_available?, true, &)

  def without_postgres(&) = with_availability(:postgres_available?, false, &)

  def with_concurrently(&) = with_availability(:concurrently_available?, true, &)

  def without_concurrently(&) = with_availability(:concurrently_available?, false, &)

  def with_telemetry(&) = with_availability(:telemetry_available?, true, &)

  def without_telemetry(&) = with_availability(:telemetry_available?, false, &)

  def with_web(&) = with_availability(:web_available?, true, &)

  def without_web(&) = with_availability(:web_available?, false, &)

  def with_layout_components(&) = with_availability(:layout_components_available?, true, &)

  def without_layout_components(&) = with_availability(:layout_components_available?, false, &)

  private

  def with_availability(name, available)
    original = BenchScenarios.method(name)
    BenchScenarios.define_singleton_method(name) { available }
    yield
  ensure
    BenchScenarios.define_singleton_method(name, original)
  end
end

Minitest::Test.include(ScenarioStubs)
