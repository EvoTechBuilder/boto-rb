# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Warnings::MonitorUrlTest < Minitest::Test
  # Only what the warning reads: the declarations by name and the production env.
  Configuration = Struct.new(:plugins, :env) do
    def declared?(name) = plugins.include?(name)
  end

  PROJECT = "orders"
  URL = "BOTO_MONITOR_URL"

  def test_telemetry_without_the_gateway_address_warns
    warnings = warnings_for(Configuration.new([:telemetry], {}))

    assert_equal [format(Boto::CLI::Warnings::MonitorUrl::MESSAGE, project: PROJECT, variable: URL)], warnings
  end

  def test_telemetry_with_the_gateway_address_does_not_warn
    assert_empty warnings_for(Configuration.new([:telemetry], { URL => "http://gateway:3000" }))
  end

  def test_project_without_telemetry_does_not_warn
    assert_empty warnings_for(Configuration.new([:cors], {}))
  end

  def test_configuration_that_could_not_be_evaluated_does_not_warn
    assert_empty warnings_for(nil)
  end

  private

  def warnings_for(configuration)
    Boto::CLI::Warnings::MonitorUrl.new(project: PROJECT, configuration: configuration).warnings
  end
end
