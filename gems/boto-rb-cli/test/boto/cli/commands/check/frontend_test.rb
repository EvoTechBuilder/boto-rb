# frozen_string_literal: true

require "test_helper"
require "support/check_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::CheckFrontendTest < Minitest::Test
  include CheckCommandHelpers

  def test_fresh_spa_client_passes_and_the_ruby_checks_skip_it
    Dir.mktmpdir do |cwd|
      write_spa_solution(cwd)
      write_client(cwd)

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 4 projects\n", out
      assert_empty err
    end
  end

  def test_stale_spa_client_fails_with_its_files_and_the_fix
    Dir.mktmpdir do |cwd|
      write_spa_solution(cwd)

      status, out, err = check_result(cwd)

      assert_equal 1, status
      assert_empty out
      assert_includes err, "#{CLIENT_PATH}\n"
      assert_includes err, "Fix: boto client painel"
    end
  end

  def test_spa_is_checked_when_named
    Dir.mktmpdir do |cwd|
      write_spa_solution(cwd)
      write_client(cwd)

      status, out, err = check_result(cwd, ["painel"])

      assert_equal 0, status
      assert_equal "No isolation violations in 1 project\n", out
      assert_empty err
    end
  end

  def test_plugin_gem_missing_from_a_spa_with_plugins_fails
    Dir.mktmpdir do |cwd|
      write_spa_solution(cwd)
      write_client(cwd)
      write_gemfiles(cwd, { "apps/painel" => EMPTY_GEMFILE })
      write(cwd, "apps/painel/config/plugins.rb", CORS_PLUGINS)
      sync_projects_gemfile(cwd)

      status, _out, err = check_result(cwd, ["painel"])

      assert_equal 1, status
      assert_includes err, %(apps/painel/config/plugins.rb uses :cors from "boto-rb-security")
    end
  end

  def test_stale_spa_client_is_not_checked_for_another_project
    Dir.mktmpdir do |cwd|
      write_spa_solution(cwd)

      assert_equal 0, check_result(cwd, ["billing"]).first
    end
  end

  def test_gateway_endpoint_on_root_warns_without_failing
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "Botofile", GATEWAY_BOTOFILE)
      write(cwd, "apps/gateway/src/endpoints/root.rb", ROOT_ENDPOINT)

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      assert_includes err, GATEWAY_ROOT_MESSAGE
    end
  end
end
