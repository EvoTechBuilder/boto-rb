# frozen_string_literal: true

require "test_helper"
require "support/check_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::CheckGemsTest < Minitest::Test
  include CheckCommandHelpers

  def test_plugin_gem_missing_from_project_gemfile_fails
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => EMPTY_GEMFILE })
      write(cwd, "apps/orders/config/plugins.rb", CORS_PLUGINS)
      sync_projects_gemfile(cwd)

      status, out, err = check_result(cwd)

      assert_equal 1, status
      assert_empty out
      assert_equal "#{UNDECLARED_CORS}\n", err
    end
  end

  def test_plugin_gem_declared_by_a_ref_succeeds
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => EMPTY_GEMFILE, "apps/billing" => SECURITY_GEMFILE })
      write(cwd, "apps/orders/config/plugins.rb", CORS_PLUGINS)
      sync_projects_gemfile(cwd)

      assert_equal 0, check_result(cwd).first
    end
  end

  def test_plugin_gem_declared_by_the_root_succeeds
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => EMPTY_GEMFILE }, root: ROOT_GEMFILE + SECURITY_LINE)
      write(cwd, "apps/orders/config/plugins.rb", CORS_PLUGINS)
      sync_projects_gemfile(cwd)

      assert_equal 0, check_result(cwd).first
    end
  end

  def test_boto_rb_plugin_needs_no_extra_gem
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => EMPTY_GEMFILE })
      write(cwd, "apps/orders/config/plugins.rb", HEALTH_PLUGINS)
      sync_projects_gemfile(cwd)

      assert_equal 0, check_result(cwd).first
    end
  end

  def test_plugin_config_that_cannot_be_evaluated_is_reported
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => EMPTY_GEMFILE })
      write(cwd, "apps/orders/config/plugins.rb", UNEVALUATED_PLUGINS)
      sync_projects_gemfile(cwd)

      status, _out, err = check_result(cwd)

      assert_equal 1, status
      assert_includes err, "apps/orders/config could not be evaluated:"
    end
  end

  def test_missing_key_in_every_file_gets_a_hint
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => EMPTY_GEMFILE })
      write(cwd, "apps/orders/config/plugins.rb", <<~RUBY)
        Boto::Plugin.configure do |plugin|
          plugin.use :cors, origins: [plugin.env.fetch("BOTO_CHECK_TEST_HINT_KEY")]
        end
      RUBY
      sync_projects_gemfile(cwd)

      status, _out, err = check_result(cwd)

      assert_equal 1, status
      assert_includes err, "apps/orders/config could not be evaluated: key not found: \"BOTO_CHECK_TEST_HINT_KEY\""
      assert_includes err, "Set it, or read it in a lambda (-> { plugin.env.fetch(\"BOTO_CHECK_TEST_HINT_KEY\") })"
    end
  end

  def test_gem_checks_do_not_run_without_project_or_root_gemfiles
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "apps/orders/config/plugins.rb", CORS_PLUGINS)

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 3 projects\n", out
      assert_empty err
    end
  end
end
