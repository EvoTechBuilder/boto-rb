# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::CheckCommandTest < Minitest::Test
  BOTOFILE = <<~BOTOFILE
    solution "shop"
    project "domain", template: :library
    project "billing", template: :webapi, refs: ["domain"]
    project "orders", template: :webapi, refs: ["billing"]
  BOTOFILE
  DOMAIN_SOURCE = <<~RUBY
    module Domain
      class Customer; end
    end
  RUBY
  BILLING_SOURCE = <<~RUBY
    class Billing::Invoice
      def customer = Domain::Customer
    end
  RUBY
  ORDERS_SOURCE = <<~RUBY
    class Orders::Order
      def invoice = Billing::Invoice
    end
  RUBY
  ORDERS_VIOLATION_SOURCE = <<~RUBY
    class Orders::Order
      def customer = Domain::Customer
    end
  RUBY
  ORDERS_PATH = "apps/orders/endpoints/order.rb"
  ROOT_GEMFILE = <<~RUBY
    source "https://rubygems.org"
    gem "boto-rb"
    eval_gemfile "Gemfile.projects"
  RUBY
  EMPTY_GEMFILE = %(source "https://rubygems.org"\n)
  STRIPE_GEMFILE = <<~RUBY
    source "https://rubygems.org"
    gem "stripe", "~> 12.0"
  RUBY
  OLD_STRIPE_GEMFILE = <<~RUBY
    source "https://rubygems.org"
    gem "stripe", "~> 11.0"
  RUBY
  SECURITY_LINE = %(gem "boto-rb-security"\n)
  SECURITY_GEMFILE = %(source "https://rubygems.org"\n#{SECURITY_LINE})
  CORS_APP = <<~RUBY
    Boto.configure do |app|
      app.use :cors
    end
  RUBY
  CORS_PLUGINS = <<~RUBY
    Boto::Plugin.configure do |plugin|
      plugin.use :cors
    end
  RUBY
  HEALTH_APP = <<~RUBY
    Boto.configure do |app|
      app.use :health
    end
  RUBY
  UNEVALUATED_APP = <<~RUBY
    Boto.configure do |app|
      app.use :cors, origins: ENV.fetch("BOTO_CHECK_TEST_MISSING_VARIABLE")
    end
  RUBY
  MYSQL_LOCK = <<~LOCK
    GEM
      remote: https://rubygems.org/
      specs:
        mysql2 (0.5.6)

    PLATFORMS
      ruby

    DEPENDENCIES
      mysql2

    BUNDLED WITH
       2.6.0
  LOCK
  RACK_LOCK = <<~LOCK
    GEM
      remote: https://rubygems.org/
      specs:
        rack (3.1.0)

    PLATFORMS
      ruby

    DEPENDENCIES
      rack

    BUNDLED WITH
       2.6.0
  LOCK
  OUT_OF_DATE_LINE = "Gemfile.projects is out of date with the projects' Gemfiles (run `boto bundle`):"
  UNDECLARED_CORS = <<~TEXT.chomp
    apps/orders/config/plugins.rb uses :cors from "boto-rb-security", which apps/orders/Gemfile does not declare (nor its refs).
    Add `gem "boto-rb-security"` to apps/orders/Gemfile and run `boto bundle`.
  TEXT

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
      assert_equal "Botofile not found in #{cwd}", error.message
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
      assert_match(/\Aboto: project "billing" is in services\/billing/, err.string)
      assert_includes err.string, "Fix: git mv services/billing apps/billing"
    end
  end

  def test_help_lists_check
    Dir.mktmpdir do |cwd|
      out = StringIO.new

      assert_equal 0, Boto::CLI::Runner.new(out: out, err: StringIO.new, cwd: cwd).run(["help"])
      assert_match(/^  check +#{Regexp.escape(Boto::CLI::Commands::Check::SUMMARY)}$/, out.string)
    end
  end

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
      write(cwd, "apps/orders/config/app.rb", CORS_APP)
      sync_projects_gemfile(cwd)

      assert_equal 0, check_result(cwd).first
    end
  end

  def test_plugin_gem_declared_by_the_root_succeeds
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => EMPTY_GEMFILE }, root: ROOT_GEMFILE + SECURITY_LINE)
      write(cwd, "apps/orders/config/app.rb", CORS_APP)
      sync_projects_gemfile(cwd)

      assert_equal 0, check_result(cwd).first
    end
  end

  def test_boto_rb_plugin_needs_no_extra_gem
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => EMPTY_GEMFILE })
      write(cwd, "apps/orders/config/app.rb", HEALTH_APP)
      sync_projects_gemfile(cwd)

      assert_equal 0, check_result(cwd).first
    end
  end

  def test_plugin_config_that_cannot_be_evaluated_is_reported
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => EMPTY_GEMFILE })
      write(cwd, "apps/orders/config/app.rb", UNEVALUATED_APP)
      sync_projects_gemfile(cwd)

      status, _out, err = check_result(cwd)

      assert_equal 1, status
      assert_includes err, "apps/orders/config could not be evaluated:"
    end
  end

  def test_blocking_gem_in_lock_warns_without_failing
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "Gemfile.lock", MYSQL_LOCK)

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 3 projects\n", out
      assert_match(/\Awarning: mysql2 blocks the reactor .* use trilogy instead\n\z/, err)
    end
  end

  def test_lock_without_blocking_gem_prints_no_warning
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "Gemfile.lock", RACK_LOCK)

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      assert_empty err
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
      write(cwd, "apps/orders/middlewares/request_id.rb", "class Orders::RequestId; end\n")

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 3 projects\n", out
      assert_equal "orders: middlewares/request_id.rb:1 defines Orders::RequestId; " \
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

  TELEMETRY_PLUGINS = <<~RUBY
    Boto::Plugin.configure do |plugin|
      plugin.use :telemetry
    end
  RUBY
  TELEMETRY_GEMFILE = <<~RUBY
    source "https://rubygems.org"
    gem "boto-rb-telemetry"
  RUBY
  MONITOR_URL_WARNING = "[boto] orders: uses :telemetry but production has no BOTO_MONITOR_URL"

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

  LOADED_UTILS_MESSAGE = "orders: utils/ is loaded as Orders::Utils (0.28); add it to paths ignore: if it is not code"

  def test_loaded_folder_warns_without_failing
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "apps/orders/utils/money.rb", "class Orders::Utils::Money; end\n")

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 3 projects\n", out
      assert_equal "#{LOADED_UTILS_MESSAGE}\n", err
    end
  end

  def test_loaded_folder_warning_follows_the_named_project
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, "apps/orders/utils/money.rb", "class Orders::Utils::Money; end\n")

      _status, _out, err = check_result(cwd, ["billing"])

      assert_empty err
    end
  end

  SPA_BOTOFILE = "#{BOTOFILE}project \"painel\", template: :spa, refs: [\"billing\"]\n"
  GATEWAY_BOTOFILE = "#{BOTOFILE}project \"gateway\", template: :gateway, refs: [\"billing\"]\n"
  CLIENT_PATH = "apps/painel/src/api/billing/client.ts"
  EMPTY_DOCUMENT = { "openapi" => "3.1.0", "paths" => {} }.freeze
  ROOT_ENDPOINT = <<~RUBY
    class Gateway::Root < Boto::Endpoint
      get "/"

      def call = {}
    end
  RUBY
  GATEWAY_ROOT_MESSAGE = format(Boto::CLI::Warnings::GatewayRoot::MESSAGE, project: "gateway")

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
      write(cwd, "apps/gateway/endpoints/root.rb", ROOT_ENDPOINT)

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      assert_includes err, GATEWAY_ROOT_MESSAGE
    end
  end

  def write_telemetry_orders(cwd)
    write_solution(cwd)
    write_gemfiles(cwd, { "apps/orders" => TELEMETRY_GEMFILE })
    write(cwd, "apps/orders/config/plugins.rb", TELEMETRY_PLUGINS)
    sync_projects_gemfile(cwd)
  end

  private

  def legacy_message(template, project, env: nil)
    format(template, { project: project, env: env }.compact)
  end

  def write_gemfiles(cwd, gemfiles, root: ROOT_GEMFILE)
    write(cwd, "Gemfile", root)
    gemfiles.each { |project_path, content| write(cwd, File.join(project_path, "Gemfile"), content) }
  end

  def sync_projects_gemfile(cwd)
    plan = Boto::Botofile.load(File.join(cwd, "Botofile"))
    write(cwd, "Gemfile.projects", Boto::CLI::Gemfiles::ProjectsGemfile.new(root: cwd, projects: plan.projects).expected)
  end

  def check_result(cwd, argv = [])
    out = StringIO.new
    err = StringIO.new
    status = check_command(argv, cwd: cwd, out: out, err: err).call
    [status, out.string, err.string]
  end

  def write_solution(cwd, orders: ORDERS_SOURCE)
    write(cwd, "Botofile", BOTOFILE)
    write(cwd, "libs/domain/endpoints/customer.rb", DOMAIN_SOURCE)
    write(cwd, "apps/billing/endpoints/invoice.rb", BILLING_SOURCE)
    write(cwd, ORDERS_PATH, orders)
  end

  def write_spa_solution(cwd)
    write_solution(cwd)
    write(cwd, "Botofile", SPA_BOTOFILE)
  end

  # The client of painel, written as `boto client` would, so the check finds it fresh.
  def write_client(cwd)
    plan = Boto::Botofile.load(File.join(cwd, "Botofile"))
    Boto::CLI::Frontend::ClientSync.new(root: cwd, solution: plan, err: StringIO.new,
                                      document_for: ->(_ref) { EMPTY_DOCUMENT }).write("painel")
  end

  def write(cwd, relative_path, content)
    path = File.join(cwd, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  def check_command(argv, cwd:, out: StringIO.new, err: StringIO.new, env: {},
                    document_for: ->(_ref) { EMPTY_DOCUMENT })
    Boto::CLI::Commands::Check.new(argv, out: out, err: err, cwd: cwd, env: env, document_for: document_for)
  end
end
