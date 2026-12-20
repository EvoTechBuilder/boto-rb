# frozen_string_literal: true

require "test_helper"
require "support/check_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::CheckWarningsTest < Minitest::Test
  include CheckCommandHelpers

  REMOVED_APP_USE = "Boto.configure do |app|\n  app.use :cors\nend\n"
  SESSIONS_PLUGINS = <<~RUBY
    Boto::Plugin.configure do |plugin|
      plugin.use :sessions
    end
  RUBY
  SESSIONS_LIFETIME_PLUGINS = <<~RUBY
    Boto::Plugin.configure do |plugin|
      plugin.use :sessions, expire_after: 8 * 3600
    end
  RUBY
  RATE_LIMIT_PLUGINS = <<~RUBY
    Boto::Plugin.configure do |plugin|
      plugin.use :rate_limit, limit: 10, period: 60
    end
  RUBY
  SIGNATURE_PLUGINS = <<~RUBY
    Boto::Plugin.configure do |plugin|
      plugin.use :auth, strategy: :signature, secret: "s" * 32
    end
  RUBY
  JWT_PLUGINS = <<~RUBY
    Boto::Plugin.configure do |plugin|
      plugin.use :auth, strategy: :jwt, algorithms: %w[HS256], secret: "s" * 32
    end
  RUBY

  def test_app_use_fails_the_check
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => EMPTY_GEMFILE })
      write(cwd, "apps/orders/config/app.rb", REMOVED_APP_USE)
      sync_projects_gemfile(cwd)

      status, _out, err = check_result(cwd)

      assert_equal 1, status
      assert_includes err, "app.use was removed in 1.0"
    end
  end

  def test_migrated_project_prints_no_migration_warning
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => SECURITY_GEMFILE })
      write(cwd, "apps/orders/config/plugins.rb", CORS_PLUGINS)
      sync_projects_gemfile(cwd)

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 3 projects\n", out
      assert_empty err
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

  def test_environment_folder_does_not_warn
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "apps/orders/config/environments/development/plugins.rb", CORS_PLUGINS)

      status, _out, err = check_result(cwd)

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

  def test_sequel_and_mysql_warn_without_failing
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "apps/orders/src/repositories/card_repository.rb", "Sequel.ilike(:title, 'x')\n")
      write(cwd, "apps/orders/config/database.yml", "url: mysql2://localhost/orders\n")

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 3 projects\n", out
      assert_includes err, "apps/orders/src/repositories/card_repository.rb:1 uses Sequel directly"
      assert_includes err, "apps/orders/config/database.yml uses MySQL"
    end
  end

  def test_daylight_saving_time_zone_warns_without_failing_the_check
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "Botofile", "#{BOTOFILE}time_zone \"Europe/Lisbon\"\n")

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 3 projects\n", out
      assert_includes err, 'Botofile: time_zone "Europe/Lisbon" has daylight saving time and no database:'
    end
  end

  def test_local_time_without_time_zone_warns_without_failing_the_check
    Dir.mktmpdir do |cwd|
      write_solution(cwd, orders: "class Orders::Order\n  field :placed_at, Boto::LocalTime\nend\n")

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      assert_includes err, "apps/orders/src/endpoints/order.rb:2: Boto::LocalTime without time_zone"
    end
  end

  def test_sessions_without_lifetime_warns_in_production_without_failing_the_check
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => SECURITY_GEMFILE })
      write(cwd, "apps/orders/config/plugins.rb", SESSIONS_PLUGINS)
      sync_projects_gemfile(cwd)

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      assert_includes err, format(Boto::CLI::Warnings::SessionsLifetime::MESSAGE, project: "orders")
    end
  end

  def test_sessions_with_lifetime_does_not_warn
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => SECURITY_GEMFILE })
      write(cwd, "apps/orders/config/plugins.rb", SESSIONS_LIFETIME_PLUGINS)
      sync_projects_gemfile(cwd)

      _status, _out, err = check_result(cwd)

      refute_includes err, "expire_after: nor max_age:"
    end
  end

  def test_rate_limit_in_memory_in_production_warns_without_failing
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => SECURITY_GEMFILE })
      write(cwd, "apps/orders/config/plugins.rb", RATE_LIMIT_PLUGINS)
      sync_projects_gemfile(cwd)

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      assert_includes err, format(Boto::CLI::Warnings::MemoryRateLimit::MESSAGE, project: "orders")
    end
  end

  def test_signature_without_tolerance_warns_without_failing
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => SECURITY_GEMFILE })
      write(cwd, "apps/orders/config/plugins.rb", SIGNATURE_PLUGINS)
      sync_projects_gemfile(cwd)

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      message = format(Boto::CLI::Warnings::SignatureTolerance::MESSAGE, project: "orders", name: ":signature")
      assert_includes err, message
    end
  end

  def test_jwt_without_issuer_warns_without_failing
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => SECURITY_GEMFILE })
      write(cwd, "apps/orders/config/plugins.rb", JWT_PLUGINS)
      sync_projects_gemfile(cwd)

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      message = format(Boto::CLI::Warnings::JwtClaims::MESSAGE, project: "orders", name: ":jwt", claim: "issuer")
      assert_includes err, message
    end
  end
end
