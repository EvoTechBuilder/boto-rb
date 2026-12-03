# frozen_string_literal: true

require "test_helper"
require "support/run_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::RunServingTest < Minitest::Test
  include RunCommandHelpers

  def test_serves_servable_projects_in_order_on_consecutive_ports
    out = StringIO.new
    assert_equal 0, run_command([], out: out)

    assert_equal [3000, 3001], @server.apps_by_port.keys
    assert_equal HOST, @server.host
    assert_includes out.string, "Boto running (Ctrl-C to stop, reload on)"
    assert_includes out.string, "  #{WEBAPI}  http://127.0.0.1:3000\n"
    assert_includes out.string, "  #{BILLING}  http://127.0.0.1:3001\n"
    refute_includes out.string, LIBRARY
  end

  def test_each_port_answers_the_health_check
    run_command([])

    response = Rack::MockRequest.new(@server.apps_by_port.fetch(3000)).get("/health/live")
    assert_equal 200, response.status
    assert_equal %({"status":"ok"}), response.body
  end

  def test_development_serves_reloading_apps
    out = StringIO.new

    assert_equal 0, run_command([], out: out)

    assert @server.apps_by_port.values.all? { |app| app.is_a?(Boto::CLI::Server::ReloadingApp) }
    assert_includes out.string, "reload on"
  end

  def test_no_reload_option_serves_the_booted_apps
    out = StringIO.new

    assert_equal 0, run_command(%w[--no-reload], out: out)

    assert @server.apps_by_port.values.all? { |app| app.is_a?(Boto::App) }
    assert_includes out.string, "Boto running (Ctrl-C to stop)\n"
    refute_includes out.string, "reload on"
  end

  def test_output_is_synced_before_serving
    out = StringIO.new

    run_command([], out: out)

    assert out.sync
  end

  def test_production_serves_the_booted_apps_without_reload
    out = StringIO.new

    assert_equal 0, run_command([], out: out, env: { "BOTO_ENV" => "production", "API_TOKENS" => "t",
                                                      "DATABASE_URL" => "sqlite://db/production.sqlite3" })

    assert @server.apps_by_port.values.all? { |app| app.is_a?(Boto::App) }
    refute_includes out.string, "reload on"
  end
end
