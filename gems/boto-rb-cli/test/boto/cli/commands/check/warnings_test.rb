# frozen_string_literal: true

require "test_helper"
require "support/check_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::CheckWarningsTest < Minitest::Test
  include CheckCommandHelpers

  def test_app_use_warns_without_changing_the_status
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "apps/orders/config/app.rb", CORS_APP)

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 3 projects\n", out
      assert_equal "#{legacy_message(Boto::CLI::Warnings::LegacyPluginConfig::USE_MESSAGE, "orders")}\n", err
    end
  end

  def test_plugins_file_does_not_warn
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "apps/orders/config/plugins.rb", CORS_PLUGINS)

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      assert_empty err
    end
  end

  def test_old_middleware_name_warns_without_changing_the_status
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "apps/orders/src/middlewares/request_id.rb", "class Orders::RequestId; end\n")

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 3 projects\n", out
      assert_equal "orders: src/middlewares/request_id.rb:1 defines Orders::RequestId; " \
                   "rename it to Orders::Middlewares::RequestId (0.29)\n", err
    end
  end

  def test_environment_file_warns_for_any_environment_on_disk
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "apps/orders/config/environments/staging.rb", "# no plugins\n")

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      message = Boto::CLI::Warnings::LegacyPluginConfig::ENVIRONMENT_FILE_MESSAGE
      assert_equal "#{legacy_message(message, "orders", env: "staging")}\n", err
    end
  end

  def test_environment_folder_does_not_warn
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "apps/orders/config/environments/development/plugins.rb", CORS_PLUGINS)

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      assert_empty err
    end
  end

  def test_legacy_warning_is_added_to_a_failing_check
    Dir.mktmpdir do |cwd|
      write_solution(cwd, orders: ORDERS_VIOLATION_SOURCE)
      write(cwd, "apps/orders/config/app.rb", CORS_APP)

      status, _out, err = check_result(cwd)

      assert_equal 1, status
      assert_includes err, ORDERS_PATH
      assert_includes err, legacy_message(Boto::CLI::Warnings::LegacyPluginConfig::USE_MESSAGE, "orders")
    end
  end

  def test_legacy_warnings_follow_the_named_project
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "apps/orders/config/app.rb", CORS_APP)
      write(cwd, "libs/domain/config/app.rb", CORS_APP)

      status, _out, err = check_result(cwd, ["billing"])

      assert_equal 0, status
      assert_empty err
    end
  end

  def test_telemetry_without_monitor_url_warns_without_failing
    Dir.mktmpdir do |cwd|
      write_telemetry_orders(cwd)

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      assert_includes err, MONITOR_URL_WARNING
    end
  end

  def test_telemetry_with_monitor_url_in_production_does_not_warn
    Dir.mktmpdir do |cwd|
      write_telemetry_orders(cwd)
      write(cwd, "apps/orders/.env.production", "BOTO_MONITOR_URL=http://gateway:3000\n")

      _status, _out, err = check_result(cwd)

      refute_includes err, MONITOR_URL_WARNING
    end
  end

  def test_project_without_telemetry_does_not_warn_about_monitor_url
    Dir.mktmpdir do |cwd|
      write_solution(cwd)

      _status, _out, err = check_result(cwd)

      refute_includes err, "BOTO_MONITOR_URL"
    end
  end

  def test_loaded_folder_warns_without_failing
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "apps/orders/src/utils/money.rb", "class Orders::Utils::Money; end\n")

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 3 projects\n", out
      assert_equal "#{LOADED_UTILS_MESSAGE}\n", err
    end
  end

  def test_loaded_folder_warning_follows_the_named_project
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "apps/orders/src/utils/money.rb", "class Orders::Utils::Money; end\n")

      _status, _out, err = check_result(cwd, ["billing"])

      assert_empty err
    end
  end

  def test_database_files_outside_http_warn_without_failing
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "libs/domain/db/migrations/20261204120000_create_products.rb", "")
      write(cwd, "libs/domain/config/database.yml", "")

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 3 projects\n", out
      assert_includes err, "note: libs/domain has 1 migration but no :database; it is never applied."
      assert_includes err, "note: libs/domain has config/database.yml but no :database; it is never read."
    end
  end

  def test_project_lockfile_warns_without_failing
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "apps/billing/Gemfile.lock", "")

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 3 projects\n", out
      assert_equal "billing: apps/billing/Gemfile.lock is never read: the solution has a single Gemfile.lock " \
                   "at the root; delete it and run boto bundle\n", err
    end
  end
end
