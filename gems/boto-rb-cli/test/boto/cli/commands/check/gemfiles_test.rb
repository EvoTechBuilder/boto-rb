# frozen_string_literal: true

require "test_helper"
require "support/check_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::CheckGemfilesTest < Minitest::Test
  include CheckCommandHelpers

  def test_gemfile_projects_out_of_date_names_the_gems_to_add
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/billing" => STRIPE_GEMFILE })

      status, _out, err = check_result(cwd)

      assert_equal 1, status
      assert_includes err, "#{OUT_OF_DATE_LINE}\n  + stripe"
    end
  end

  def test_gemfile_projects_up_to_date_succeeds
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/billing" => STRIPE_GEMFILE })
      sync_projects_gemfile(cwd)

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      assert_empty err
    end
  end

  def test_gemfile_conflict_is_reported_as_a_problem
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/billing" => STRIPE_GEMFILE, "apps/orders" => OLD_STRIPE_GEMFILE })

      status, _out, err = check_result(cwd)

      assert_equal 1, status
      assert_includes err, "has conflicting versions across projects:"
    end
  end

  def test_gemfile_check_runs_when_a_project_is_named
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/billing" => STRIPE_GEMFILE })

      status, _out, err = check_result(cwd, ["domain"])

      assert_equal 1, status
      assert_includes err, OUT_OF_DATE_LINE
    end
  end
end
