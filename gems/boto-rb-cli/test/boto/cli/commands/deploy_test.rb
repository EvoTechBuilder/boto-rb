# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "support/inline_worker_pool"
require "boto/security"
require "tmpdir"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::DeployCommandTest < Minitest::Test
  BOTOFILE = <<~BOTOFILE
    solution "loja"
    project "dominio", template: :library
    project "pedidos", template: :webapi, refs: %w[dominio]
    project "clientes", template: :webapi
  BOTOFILE
  PREPARE_OUTPUT = <<~TEXT
    Preparing pedidos in %<out>s
      projects  pedidos, dominio
      skipped   clientes
    Ready: run `boto deploy` in %<out>s
  TEXT
  BUNDLE_CONFIG = <<~YAML
    ---
    BUNDLE_DEPLOYMENT: "true"
    BUNDLE_WITHOUT: "development:test:boto_project_clientes"
  YAML
  SUCCEEDING_RUNNER = ->(_command, chdir:, env:) { true }
  FAILING_RUNNER = ->(_command, chdir:, env:) { false }
  DEPLOY_HOST = Boto::CLI::Commands::Deploy::DEPLOY_HOST
  BOOT_ENV = { "API_TOKENS" => "t", "DATABASE_URL" => "sqlite://db/production.sqlite3" }.freeze
  STAGING_DATABASE = "staging:\n  url: \"sqlite://db/staging.sqlite3\"\n"
  HEALTH_PLUGINS = "Boto::Plugin.configure do |plugin|\n  plugin.use :health\nend\n"

  # Like the server in run_test.rb: records what the run hands to it, never serves.
  class FakeServer
    attr_reader :apps_by_port, :host

    def initialize(apps_by_port, host:)
      @apps_by_port = apps_by_port
      @host = host
    end

    def bind = self

    def run; end
  end

  def test_prepare_copies_installs_and_reports
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)
      calls = []
      runner = lambda do |command, chdir:, env:|
        calls << [command, chdir, env]
        true
      end
      out_io = StringIO.new

      assert_equal 0, deploy(["prepare", "pedidos", "--out", out], root, out: out_io, runner: runner).call
      assert_equal format(PREPARE_OUTPUT, out: out), out_io.string
      assert_equal BUNDLE_CONFIG, File.read(File.join(out, ".bundle/config"))
      env = { "BUNDLE_GEMFILE" => File.join(out, "Gemfile"), "BUNDLE_APP_CONFIG" => File.join(out, ".bundle") }
      assert_equal [[%w[bundle install], out, env]], calls
      assert_path_exists File.join(out, "apps/pedidos/src/endpoints/order.rb")
      refute_path_exists File.join(out, "apps/clientes")
    end
  end

  def test_prepare_without_out_raises_usage
    Dir.mktmpdir do |base|
      root, = paths(base)
      write_solution(root)

      assert_usage_error(%w[prepare pedidos], root)
    end
  end

  def test_prepare_without_project_raises_usage
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)

      assert_usage_error(["prepare", "--out", out], root)
    end
  end

  def test_prepare_uses_boto_project_without_argument
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)

      assert_equal 0, deploy(["prepare", "--out", out], root, env: { "BOTO_PROJECT" => "pedidos" }).call
      assert_path_exists File.join(out, "apps/pedidos/src/endpoints/order.rb")
      refute_path_exists File.join(out, "apps/clientes")
    end
  end

  def test_prepare_argument_wins_over_boto_project
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)

      assert_equal 0, deploy(["prepare", "pedidos", "--out", out], root, env: { "BOTO_PROJECT" => "ghost" }).call
      assert_path_exists File.join(out, "apps/pedidos/src/endpoints/order.rb")
    end
  end

  def test_prepare_unknown_boto_project_raises
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)

      error = assert_raises(Boto::CLI::Error) do
        deploy(["prepare", "--out", out], root, env: { "BOTO_PROJECT" => "ghost" }).call
      end
      assert_equal %(unknown project "ghost" (from BOTO_PROJECT)), error.message
    end
  end

  def test_unknown_project_raises
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)

      error = assert_raises(Boto::CLI::Error) { deploy(["prepare", "ghost", "--out", out], root).call }
      assert_equal %(unknown project "ghost"), error.message
    end
  end

  def test_library_project_raises
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)

      error = assert_raises(Boto::CLI::Error) { deploy(["prepare", "dominio", "--out", out], root).call }
      assert_equal %(project "dominio" (library) cannot be deployed: only HTTP and frontend projects run as a service),
                   error.message
    end
  end

  def test_out_inside_the_solution_raises
    Dir.mktmpdir do |base|
      root, = paths(base)
      write_solution(root)
      out = File.join(root, "deploy")

      error = assert_raises(Boto::CLI::Error) { deploy(["prepare", "pedidos", "--out", out], root).call }
      assert_equal "--out must be outside the solution", error.message
    end
  end

  def test_out_not_empty_raises
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)
      FileUtils.mkdir_p(out)
      File.write(File.join(out, "old.txt"), "x")

      error = assert_raises(Boto::CLI::Error) { deploy(["prepare", "pedidos", "--out", out], root).call }
      assert_equal "--out DIR is not empty", error.message
    end
  end

  def test_failed_install_returns_failure
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)
      err = StringIO.new

      status = deploy(["prepare", "pedidos", "--out", out], root, err: err, runner: FAILING_RUNNER).call
      assert_equal 1, status
      assert_equal "bundle install failed in #{out}\n", err.string
    end
  end

  def test_deploy_with_positional_raises_usage
    Dir.mktmpdir do |base|
      root, = paths(base)
      write_solution(root)

      assert_usage_error(["pedidos"], root)
    end
  end

  def test_deploy_serves_the_only_http_project_in_production
    Dir.mktmpdir do |base|
      root = create_solution(base, [%w[library dominio], %w[webapi pedidos]])
      write(root, "apps/pedidos/.env.production", "PORT=4600\n")

      assert_equal 0, serve(root)
      assert_equal [4600], @server.apps_by_port.keys
      assert_equal DEPLOY_HOST, @server.host
    end
  end

  def test_deploy_of_a_web_project_without_secret_key_raises
    Dir.mktmpdir do |base|
      root = create_solution(base, [%w[web painel]])

      error = assert_raises(Boto::CLI::Error) { serve(root, env: { "BOTO_SECRET_KEY" => "" }) }

      assert_includes error.message, "BOTO_SECRET_KEY"
      assert_nil @server
    end
  end

  def test_deploy_of_a_web_project_with_credentials_leaves_the_secret_key_to_the_boot
    Dir.mktmpdir do |base|
      root = create_solution(base, [%w[web painel]])
      write(root, "apps/painel/config/credentials.yml.enc", "boto1:x:y:z")

      error = assert_raises(StandardError) { serve(root, env: { "BOTO_SECRET_KEY" => "" }) }

      refute_includes error.message, "is a web project and needs BOTO_SECRET_KEY"
    end
  end

  def test_deploy_syncs_output_before_serving
    Dir.mktmpdir do |base|
      root = create_solution(base, [%w[webapi pedidos]])
      out = StringIO.new

      Boto::CLI::Commands::Deploy.new([], out: out, err: StringIO.new, cwd: root,
                                          server_factory: lambda { |apps_by_port, host:, **|
                                            FakeServer.new(apps_by_port, host: host)
                                          },
                                          worker_pool_factory: InlineWorkerPool.factory,
                                          env: BOOT_ENV).call

      assert out.sync
    end
  end

  def test_deploy_respects_boto_env
    Dir.mktmpdir do |base|
      root = create_solution(base, [%w[webapi pedidos]])
      write(root, "apps/pedidos/.env.production", "PORT=4600\n")
      write(root, "apps/pedidos/.env.staging", "PORT=4700\n")
      write(root, "apps/pedidos/config/database.yml", STAGING_DATABASE)

      serve(root, env: { "BOTO_ENV" => "staging" })
      assert_equal [4700], @server.apps_by_port.keys
    end
  end

  def test_deploy_uses_the_process_port
    Dir.mktmpdir do |base|
      root = create_solution(base, [%w[webapi pedidos]])
      write(root, "apps/pedidos/.env.production", "PORT=4600\n")

      serve(root, env: { "PORT" => "4567" })
      assert_equal [4567], @server.apps_by_port.keys
    end
  end

  def test_deploy_with_several_http_projects_raises
    Dir.mktmpdir do |base|
      root = create_solution(base, [%w[webapi pedidos], %w[library dominio], %w[webapi clientes]])

      error = assert_raises(Boto::CLI::Error) { serve(root) }
      assert_equal "this solution has 2 services (pedidos, clientes); " \
                   "build the image with `boto deploy prepare <project>`", error.message
    end
  end

  def test_deploy_without_http_project_raises
    Dir.mktmpdir do |base|
      root = create_solution(base, [%w[library dominio]])

      error = assert_raises(Boto::CLI::Error) { serve(root) }
      assert_equal "no service to deploy in this solution: build it with `boto deploy prepare <project>`",
                   error.message
    end
  end

  def test_deploy_serves_the_dist_of_a_lone_frontend
    Dir.mktmpdir do |base|
      root = create_frontend_solution(base)

      assert_equal 0, serve(root)
      assert_equal [3000], @server.apps_by_port.keys
      response = Rack::MockRequest.new(@server.apps_by_port.values.first).get("/orders")
      assert_equal 200, response.status
      assert_equal "<html>painel</html>", response.body
    end
  end

  def test_deploy_frontend_takes_the_process_port
    Dir.mktmpdir do |base|
      root = create_frontend_solution(base)

      serve(root, env: { "PORT" => "4567" })
      assert_equal [4567], @server.apps_by_port.keys
    end
  end

  def test_deploy_frontend_without_plugins_is_served_as_files
    Dir.mktmpdir do |base|
      root = create_frontend_solution(base)

      serve(root)
      assert_instance_of Boto::StaticSite, @server.apps_by_port.values.first
    end
  end

  def test_deploy_frontend_with_plugins_runs_as_an_app
    Dir.mktmpdir do |base|
      root = create_frontend_solution(base, plugins: true)

      assert_equal 0, serve(root)
      assert_equal [3000], @server.apps_by_port.keys
      app = @server.apps_by_port.values.first
      assert_equal "<html>painel</html>", Rack::MockRequest.new(app).get("/").body
      assert_equal 200, Rack::MockRequest.new(app).get("/health/live").status
    end
  end

  def test_deploy_frontend_with_plugins_without_dist_raises
    Dir.mktmpdir do |base|
      root = create_frontend_solution(base, dist: false, plugins: true)

      error = assert_raises(Boto::App::BootError) { serve(root) }
      assert_includes error.message, "dist directory not found"
    end
  end

  def test_deploy_frontend_without_dist_raises
    Dir.mktmpdir do |base|
      root = create_frontend_solution(base, dist: false)

      error = assert_raises(Boto::CLI::Error) { serve(root) }
      assert_includes error.message, "dist directory not found"
    end
  end

  def test_deploy_passes_shutdown_options_to_run
    Dir.mktmpdir do |base|
      root = create_solution(base, [%w[webapi pedidos]])

      assert_equal 0, serve(root, ["--shutdown-timeout", "5", "--drain-delay", "1"])
      error = assert_raises(Boto::CLI::Error) { serve(root, ["--shutdown-timeout", "0"]) }
      assert_equal %(invalid shutdown timeout "0.0"), error.message
      error = assert_raises(Boto::CLI::Error) { serve(root, ["--drain-delay=-1"]) }
      assert_equal %(invalid drain delay "-1.0"), error.message
    end
  end

  def test_deploy_io_timeout_comes_from_the_flag_or_the_env
    Dir.mktmpdir do |base|
      root = create_solution(base, [%w[webapi pedidos]])

      assert_equal 0, serve(root)
      assert_in_delta 30.0, @io_timeout
      assert_equal 0, serve(root, ["--io-timeout", "4"], env: { "BOTO_IO_TIMEOUT" => "9" })
      assert_in_delta 4.0, @io_timeout
      assert_equal 0, serve(root, [], env: { "BOTO_IO_TIMEOUT" => "9" })
      assert_in_delta 9.0, @io_timeout
      error = assert_raises(Boto::CLI::Error) { serve(root, ["--io-timeout", "0"]) }
      assert_equal %(invalid io timeout "0.0" (a positive number of seconds)), error.message
    end
  end

  def test_deploy_passes_io_timeout_to_run
    Dir.mktmpdir do |base|
      assert_equal %w[--io-timeout 30], deploy([], base).send(:run_argv, "pedidos", {}).last(4).first(2)
      assert_equal %w[--io-timeout 7.0], deploy([], base).send(:run_argv, "pedidos", io_timeout: 7.0).last(4).first(2)
      from_env = deploy([], base, env: { "BOTO_IO_TIMEOUT" => "8" })
      assert_equal %w[--io-timeout 8.0], from_env.send(:run_argv, "pedidos", {}).last(4).first(2)
    end
  end

  def test_deploy_validates_processes_through_run
    Dir.mktmpdir do |base|
      root = create_solution(base, [%w[webapi pedidos]])

      assert_equal 0, serve(root, ["--processes", "2"])
      error = assert_raises(Boto::CLI::Error) { serve(root, ["--processes", "0"]) }
      assert_equal %(invalid processes "0" (a positive integer or auto)), error.message
    end
  end

  def test_deploy_passes_processes_to_run_defaulting_to_auto
    Dir.mktmpdir do |base|
      command = deploy([], base)

      assert_equal %w[--processes auto], command.send(:run_argv, "pedidos", {}).last(2)
      assert_equal %w[--processes 3], command.send(:run_argv, "pedidos", processes: "3").last(2)
      from_env = deploy([], base, env: { "BOTO_PROCESSES" => "4" })
      assert_equal %w[--processes 4], from_env.send(:run_argv, "pedidos", {}).last(2)
      assert_equal %w[--processes 2], from_env.send(:run_argv, "pedidos", processes: "2").last(2)
    end
  end

  def test_deploy_rejects_out_and_extra_positionals
    Dir.mktmpdir do |base|
      root = create_solution(base, [%w[webapi pedidos]])

      assert_serve_usage_error(["pedidos"], root)
      assert_serve_usage_error(["--out", "elsewhere"], root)
    end
  end

  def test_prepare_management_ui_ships_the_root_without_projects
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)
      calls = []
      runner = lambda do |command, chdir:, env:|
        calls << command
        true
      end

      assert_equal 0, deploy(["prepare", "management-ui", "--out", out], root, runner: runner).call
      assert_path_exists File.join(out, "Gemfile")
      assert_empty Boto::Botofile.load(File.join(out, "Botofile")).projects
      refute_path_exists File.join(out, "apps")
      refute_path_exists File.join(out, "libs")
      assert_includes File.read(File.join(out, ".bundle/config")), "boto_project_pedidos"
      assert_equal [%w[bundle install]], calls
    end
  end

  def test_deploy_management_ui_without_boto_project_has_no_service
    Dir.mktmpdir do |base|
      root = create_management_ui_solution(base)

      error = assert_raises(Boto::CLI::Error) { serve(root) }
      assert_equal Boto::CLI::Commands::Deploy::NO_SERVICE_MESSAGE, error.message
    end
  end

  def test_deploy_serves_the_management_ui_on_the_process_port
    Dir.mktmpdir do |base|
      root = create_management_ui_solution(base)

      assert_equal 0, serve(root, env: management_ui_env(base))
      assert_equal [4567], @server.apps_by_port.keys
      assert_equal DEPLOY_HOST, @server.host
      assert_instance_of Boto::ManagementUi::App, @server.apps_by_port.values.first
    end
  end

  def test_deploy_management_ui_without_production_variables_raises
    Dir.mktmpdir do |base|
      root = create_management_ui_solution(base)
      env = management_ui_env(base).reject { |name, _| name == "BOTO_MONITOR_TOKEN" }

      error = assert_raises(ArgumentError) { serve(root, env: env) }
      assert_includes error.message, "BOTO_MONITOR_TOKEN"
    end
  end

  def test_help_documents_the_deploy_options
    assert_includes Boto::CLI::Commands::Deploy.help, "--shutdown-timeout N"
    assert_includes Boto::CLI::Commands::Deploy.help, "--drain-delay N"
    assert_includes Boto::CLI::Commands::Deploy.help, "--io-timeout N"
    assert_includes Boto::CLI::Commands::Deploy.help, "--processes N"
    assert_includes Boto::CLI::Commands::Deploy.help, "--out DIR"
  end

  private

  # Builds a real solution with the generators, so the Run that deploy delegates to can boot it.
  def create_solution(base, projects)
    quiet = { out: StringIO.new, err: StringIO.new }
    Boto::CLI::Commands::New.new(["loja"], cwd: base, **quiet).call
    dir = File.join(base, "loja")
    projects.each { |template, name| Boto::CLI::Commands::Add.new([template, name], cwd: dir, **quiet).call }
    dir
  end

  # The generated webapi reads its tokens and its production database from the env when it boots.
  def serve(root, argv = [], env: {})
    factory = lambda do |apps_by_port, host:, io_timeout: nil, **|
      @io_timeout = io_timeout
      @server = FakeServer.new(apps_by_port, host: host)
    end
    Boto::CLI::Commands::Deploy.new(argv, out: StringIO.new, err: StringIO.new, cwd: root,
                                          server_factory: factory, worker_pool_factory: InlineWorkerPool.factory,
                                          env: BOOT_ENV.merge(env)).call
  end

  # A spa solution by hand: no generator, so the test does not depend on the template's files.
  def create_frontend_solution(base, dist: true, plugins: false)
    root = File.join(base, "loja")
    write(root, "Botofile", %(solution "loja"\nproject "painel", template: :spa\n))
    write(root, "apps/painel/dist/index.html", "<html>painel</html>") if dist
    write(root, "apps/painel/config/plugins.rb", HEALTH_PLUGINS) if plugins
    root
  end

  # The reduced solution `boto deploy prepare management-ui` writes: a Botofile with no projects.
  def create_management_ui_solution(base)
    root = File.join(base, "loja")
    write(root, "Botofile", %(solution "loja"\n))
    root
  end

  def management_ui_env(base)
    hash = Boto::Security::Password.hash("segredo")
    { "BOTO_PROJECT" => "management-ui", "PORT" => "4567", "BOTO_MONITOR_TOKEN" => "monitor-token",
      "DATABASE_URL" => "sqlite://#{File.join(base, 'monitor.sqlite3')}", "BOTO_MANAGEMENT_USERS" => "ana:#{hash}" }
  end

  def assert_serve_usage_error(argv, root)
    error = assert_raises(Boto::CLI::Error) { serve(root, argv) }
    assert_equal Boto::CLI::Commands::Deploy::USAGE, error.message
  end

  def paths(base)
    [File.join(base, "loja"), File.join(base, "deploy")]
  end

  def write_solution(root)
    write(root, "Botofile", BOTOFILE)
    write(root, "libs/dominio/src/endpoints/customer.rb", "class Dominio::Customer; end\n")
    write(root, "apps/pedidos/src/endpoints/order.rb", "class Pedidos::Order; end\n")
    write(root, "apps/clientes/src/endpoints/client.rb", "class Clientes::Client; end\n")
    %w[Gemfile Gemfile.projects Gemfile.lock .ruby-version].each { write(root, it, "x") }
  end

  def write(root, relative_path, content)
    path = File.join(root, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  def deploy(argv, root, out: StringIO.new, err: StringIO.new, runner: SUCCEEDING_RUNNER, env: {})
    Boto::CLI::Commands::Deploy.new(argv, out: out, err: err, cwd: root, process_runner: runner, env: env)
  end

  def assert_usage_error(argv, root)
    error = assert_raises(Boto::CLI::Error) { deploy(argv, root).call }
    assert_equal Boto::CLI::Commands::Deploy::USAGE, error.message
  end
end
