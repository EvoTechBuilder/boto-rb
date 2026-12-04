# frozen_string_literal: true

require "test_helper"
require "support/run_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::RunWarningsTest < Minitest::Test
  include RunCommandHelpers

  def test_telemetry_without_the_management_ui_warns_once_in_development
    with_solution([["webapi", "telemetered"]]) do |dir|
      write_telemetry(dir, "telemetered")
      err = StringIO.new

      run_command([], cwd: dir, err: err)

      assert_equal 1, err.string.scan(Boto::CLI::Warnings::TelemetryManagementUi::MESSAGE).size
    end
  end

  def test_no_telemetry_warning_without_telemetry
    with_solution([["webapi", "plain"]]) do |dir|
      err = StringIO.new

      run_command([], cwd: dir, err: err)

      refute_includes err.string, "[boto] telemetry"
    end
  end

  def test_development_serves_with_a_reactor_monitor
    run_command(%w[--no-reload])

    assert_kind_of Boto::CLI::Server::ReactorMonitor, @monitor
  end

  def test_production_serves_without_a_reactor_monitor
    run_command(%w[--no-reload], env: { "BOTO_ENV" => "production", "API_TOKENS" => "t",
                                        "DATABASE_URL" => "sqlite://db/production.sqlite3" })

    assert_nil @monitor
  end
end
