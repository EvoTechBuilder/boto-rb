# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Warnings::TelemetryGatewayTest < Minitest::Test
  Plan = Struct.new(:projects)
  Project = Struct.new(:name, :template)
  Configuration = Struct.new(:plugins) do
    def declared?(name) = plugins.include?(name)
  end

  MESSAGE = Boto::CLI::Warnings::TelemetryGateway::MESSAGE

  def test_telemetry_without_a_gateway_warns_once
    warnings = warnings_for(projects: [project("orders", :webapi)], plugins: { "orders" => [:telemetry] })

    assert_equal [MESSAGE], warnings
  end

  def test_telemetry_with_a_gateway_in_the_solution_does_not_warn
    warnings = warnings_for(projects: [project("orders", :webapi), project("edge", :gateway)],
                            plugins: { "orders" => [:telemetry] })

    assert_empty warnings
  end

  def test_solution_without_telemetry_does_not_warn
    warnings = warnings_for(projects: [project("orders", :webapi)], plugins: { "orders" => [:cors] })

    assert_empty warnings
  end

  def test_project_whose_configuration_cannot_be_read_is_not_counted
    failing = ->(_name) { raise StandardError, "broken config" }
    warning = Boto::CLI::Warnings::TelemetryGateway.new(plan: Plan.new([project("orders", :webapi)]),
                                                     configuration_for: failing)

    assert_empty warning.warnings
  end

  private

  def project(name, template) = Project.new(name, template)

  def warnings_for(projects:, plugins:)
    configuration_for = ->(name) { Configuration.new(plugins.fetch(name, [])) }
    Boto::CLI::Warnings::TelemetryGateway.new(plan: Plan.new(projects), configuration_for: configuration_for).warnings
  end
end
