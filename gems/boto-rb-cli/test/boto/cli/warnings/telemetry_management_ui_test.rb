# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Warnings::TelemetryManagementUiTest < Minitest::Test
  Plan = Struct.new(:projects)
  Project = Struct.new(:name)
  Configuration = Struct.new(:plugins) do
    def declared?(name) = plugins.include?(name)
  end

  MESSAGE = Boto::CLI::Warnings::TelemetryManagementUi::MESSAGE

  def test_telemetry_without_the_management_ui_warns_once
    warnings = warnings_for(projects: [project("orders")], plugins: { "orders" => [:telemetry] })

    assert_equal [MESSAGE], warnings
  end

  def test_telemetry_with_the_management_ui_companion_does_not_warn
    warnings = warnings_for(projects: [project("orders")], plugins: { "orders" => [:telemetry] },
                            companions: [:management_ui])

    assert_empty warnings
  end

  def test_solution_without_telemetry_does_not_warn
    warnings = warnings_for(projects: [project("orders")], plugins: { "orders" => [:cors] })

    assert_empty warnings
  end

  def test_project_whose_configuration_cannot_be_read_is_not_counted
    failing = ->(_name) { raise StandardError, "broken config" }
    warning = Boto::CLI::Warnings::TelemetryManagementUi.new(plan: Plan.new([project("orders")]), companions: [],
                                                             configuration_for: failing)

    assert_empty warning.warnings
  end

  private

  def project(name) = Project.new(name)

  def warnings_for(projects:, plugins:, companions: [])
    configuration_for = ->(name) { Configuration.new(plugins.fetch(name, [])) }
    Boto::CLI::Warnings::TelemetryManagementUi.new(plan: Plan.new(projects), companions: companions,
                                                   configuration_for: configuration_for).warnings
  end
end
