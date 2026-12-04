# frozen_string_literal: true

require "fileutils"
require "stringio"
require "tmpdir"

module CheckCommandHelpers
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

  ORDERS_PATH = "apps/orders/src/endpoints/order.rb"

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

  LOADED_UTILS_MESSAGE = "orders: src/utils/ is loaded as Orders::Utils (0.28); add it to paths ignore: if it is not code"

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
    write(cwd, "libs/domain/src/endpoints/customer.rb", DOMAIN_SOURCE)
    write(cwd, "apps/billing/src/endpoints/invoice.rb", BILLING_SOURCE)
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
