# frozen_string_literal: true

require "test_helper"
require "support/run_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::RunMonitorTest < Minitest::Test
  include RunCommandHelpers

  def test_development_outside_loopback_gives_the_projects_a_monitor_token
    assert_equal 0, run_monitored(%w[--no-reload --host 0.0.0.0])

    assert_equal GENERATED_TOKEN, project_env(3000)[MONITOR_VARIABLE]
  end

  def test_loopback_hosts_do_not_generate_a_monitor_token
    %w[127.0.0.1 127.0.0.2 localhost].each do |host|
      run_monitored(["--no-reload", "--host", host])

      assert_nil project_env(3000)[MONITOR_VARIABLE], host
    end
  end

  def test_a_monitor_token_already_set_is_kept
    run_monitored(%w[--no-reload --host 0.0.0.0], env: { MONITOR_VARIABLE => DEV_TOKEN })

    assert_equal DEV_TOKEN, project_env(3000)[MONITOR_VARIABLE]
  end

  def test_production_does_not_generate_a_monitor_token
    production = { "BOTO_ENV" => "production", "API_TOKENS" => "t", "DATABASE_URL" => "sqlite://db/production.sqlite3" }
    run_monitored(%w[--no-reload --host 0.0.0.0], env: production)

    assert_nil project_env(3000)[MONITOR_VARIABLE]
  end
end
