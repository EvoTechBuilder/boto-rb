# frozen_string_literal: true

require "test_helper"
require "support/check_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::CheckIsolationTest < Minitest::Test
  include CheckCommandHelpers

  def test_clean_solution_succeeds
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      out = StringIO.new
      err = StringIO.new

      assert_equal 0, check_command([], cwd: cwd, out: out, err: err).call
      assert_equal "No isolation violations in 3 projects\n", out.string
      assert_empty err.string
    end
  end

  def test_violation_reports_path_constant_and_fix
    Dir.mktmpdir do |cwd|
      write_solution(cwd, orders: ORDERS_VIOLATION_SOURCE)
      out = StringIO.new
      err = StringIO.new

      assert_equal 1, check_command([], cwd: cwd, out: out, err: err).call
      assert_empty out.string
      assert_includes err.string, ORDERS_PATH
      assert_includes err.string, "Domain::Customer"
      assert_includes err.string, "Fix: boto ref orders domain"
    end
  end

  def test_project_argument_limits_the_check
    Dir.mktmpdir do |cwd|
      write_solution(cwd, orders: ORDERS_VIOLATION_SOURCE)
      out = StringIO.new
      err = StringIO.new

      assert_equal 0, check_command(["billing"], cwd: cwd, out: out, err: err).call
      assert_equal "No isolation violations in 1 project\n", out.string
      assert_empty err.string
    end
  end

  def test_boto_project_is_the_default_project
    Dir.mktmpdir do |cwd|
      write_solution(cwd, orders: ORDERS_VIOLATION_SOURCE)
      out = StringIO.new

      assert_equal 0, check_command([], cwd: cwd, out: out, env: { "BOTO_PROJECT" => "billing" }).call
      assert_equal "No isolation violations in 1 project\n", out.string
    end
  end

  def test_project_argument_wins_over_boto_project
    Dir.mktmpdir do |cwd|
      write_solution(cwd, orders: ORDERS_VIOLATION_SOURCE)
      err = StringIO.new

      assert_equal 1, check_command(["orders"], cwd: cwd, err: err, env: { "BOTO_PROJECT" => "billing" }).call
      assert_includes err.string, ORDERS_PATH
    end
  end

  def test_unknown_boto_project_raises
    Dir.mktmpdir do |cwd|
      write_solution(cwd)

      error = assert_raises(Boto::CLI::Error) { check_command([], cwd: cwd, env: { "BOTO_PROJECT" => "nope" }).call }
      assert_equal %(unknown project "nope" (from BOTO_PROJECT)), error.message
    end
  end

  def test_unknown_project_raises
    Dir.mktmpdir do |cwd|
      write_solution(cwd)

      error = assert_raises(Boto::CLI::Error) { check_command(["nope"], cwd: cwd).call }
      assert_equal %(unknown project "nope"), error.message
    end
  end

  def test_extra_arguments_raise_usage
    Dir.mktmpdir do |cwd|
      write_solution(cwd)

      error = assert_raises(Boto::CLI::Error) { check_command(%w[billing orders], cwd: cwd).call }
      assert_equal "Usage: boto check [project]", error.message
    end
  end

  def test_missing_botofile_raises
    Dir.mktmpdir do |cwd|
      error = assert_raises(Boto::CLI::Error) { check_command([], cwd: cwd).call }
      assert_equal "Botofile not found in #{cwd} or its parents", error.message
    end
  end

  def test_legacy_services_folder_exits_one_with_fix
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      FileUtils.mkdir_p(File.join(cwd, "services"))
      FileUtils.mv(File.join(cwd, "apps/billing"), File.join(cwd, "services/billing"))
      out = StringIO.new
      err = StringIO.new

      assert_equal 1, Boto::CLI::Runner.new(out: out, err: err, cwd: cwd).run(["check"])
      assert_empty out.string
      assert_match(%r{\Aboto: project "billing" is in services/billing}, err.string)
      assert_includes err.string, "Fix: git mv services/billing apps/billing"
    end
  end

  def test_help_lists_check
    Dir.mktmpdir do |cwd|
      out = StringIO.new

      assert_equal 0, Boto::CLI::Runner.new(out: out, err: StringIO.new, cwd: cwd).run(["help"])
      assert_match(/^  check +#{Regexp.escape(Boto::CLI::Commands::Check::SUMMARY)}$/o, out.string)
    end
  end
end
