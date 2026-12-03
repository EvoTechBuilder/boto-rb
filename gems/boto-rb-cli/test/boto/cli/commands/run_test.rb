# frozen_string_literal: true

require "test_helper"
require "async"
require "fileutils"
require "json"
require "rack/mock"
require "stringio"
require "support/fake_template_gem"
require "support/inline_worker_pool"
require "tmpdir"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::RunCommandTest < Minitest::Test
  SOLUTION_NAME = "shop"
  LIBRARY = "rundomain"
  WEBAPI = "runapi"
  BILLING = "runbilling"
  HOST = "127.0.0.1"
  LIFECYCLE = "runlifecycle"
  RELOAD_API = "reloadapi"
  DEV_TOKEN = "dev-token"
  GENERATED_TOKEN = "generated-token"
  MONITOR_VARIABLE = "BOTO_MONITOR_TOKEN"
  GATEWAY = "borda"
  CATALOG = "catalogo"
  PEDIDOS = "pedidos"
  PAINEL = "painel"
  USERS = "users"
  GATEWAY_TEMPLATE = "gateway_api"
  SERVICE_TEMPLATE = "service_api"
  # The tests inject the free ports they expect; a real pick would make the expected ports depend on the OS.
  NO_FREE_PORT = ->(_host) { raise "a free port was not expected in this test" }
  NO_WORKER_POOL = ->(**) { raise "a worker pool was not expected in this test" }

  # Records the lifecycle calls of the plugin declared by the solution's config/app.rb.
  class LifecycleRecorder < Boto::Plugin
    EVENTS = []

    def start = EVENTS << :start
    def stop = EVENTS << :stop
  end

  class FakeServer
    attr_reader :apps_by_port, :host, :bound

    def initialize(apps_by_port, host:)
      @apps_by_port = apps_by_port
      @host = host
    end

    def bind
      @bound = true
      self
    end

    def run; end
  end

  class InterruptedServer < FakeServer
    def run = raise(Interrupt)
  end

  # Like Server#run, runs the block inside a reactor; the signals of the subclass arrive before the block.
  class SignalingServer < FakeServer
    SIGNAL_SETTLE = 0.01
    attr_reader :drain_calls

    def self.signals = []

    def initialize(apps_by_port, host:)
      super
      @drain_calls = []
    end

    def run
      Async do
        self.class.signals.each do |name|
          Process.kill(name, Process.pid)
          sleep SIGNAL_SETTLE
        end
        yield self
      end
    end

    def drain(delay:, timeout:, interrupted:)
      @drain_calls << { delay: delay, timeout: timeout, interrupted: interrupted.call }
      true
    end
  end

  # Runs the given script with the apps instead of waiting for requests from outside.
  class ScriptedServer < FakeServer
    def initialize(apps_by_port, host:, script:)
      super(apps_by_port, host: host)
      @script = script
    end

    def run = @script.call(apps_by_port)
  end

  # Stands in for Frontend::ViteProcess: records its start and stop in the events, and fails to start when asked.
  class FakeVite
    attr_reader :options

    def initialize(events, options, error: nil)
      @events = events
      @options = options
      @error = error
    end

    def start
      raise @error if @error

      @events << [:spawn, File.basename(@options.fetch(:dir))]
    end

    def stop = @events << [:stop, File.basename(@options.fetch(:dir))]
  end

  # Stands in for Frontend::ClientSync: records the frontends it writes, and fails when asked.
  class FakeClientSync
    def initialize(events, error: nil)
      @events = events
      @error = error
    end

    def write(name)
      @events << [:client, name]
      raise @error if @error
    end
  end

  class TermServer < SignalingServer
    def self.signals = %w[TERM]
  end

  class TermThenIntServer < SignalingServer
    def self.signals = %w[TERM INT]
  end

  # Booting loads the projects with Zeitwerk, so the shared solution is built once for this class.
  def self.solution_dir
    @solution_dir ||= create_solution(Dir.mktmpdir, [["library", LIBRARY], ["webapi", WEBAPI], ["webapi", BILLING]])
                      .tap { |dir| Minitest.after_run { FileUtils.remove_entry(File.dirname(dir)) } }
  end

  def self.create_solution(root, projects)
    quiet = { out: StringIO.new, err: StringIO.new }
    Boto::CLI::Commands::New.new([SOLUTION_NAME], cwd: root, **quiet).call
    dir = File.join(root, SOLUTION_NAME)
    projects.each { |template, name| Boto::CLI::Commands::Add.new([template, name], cwd: dir, **quiet).call }
    dir
  end

  def test_development_reload_watches_extra_top_level_folders
    assert_includes reload_output("utils/label.rb", "class #{FOLDERS_NAMESPACE}::Utils::Label; end\n"),
                    "(1 file changed)"
  end

  def test_development_reload_watches_the_declared_models_folder
    assert_includes reload_output("domain/models/order.rb", "class #{FOLDERS_NAMESPACE}::Order; end\n"),
                    "(1 file changed)"
  end

  def test_development_reload_ignores_reserved_folders
    refute_includes reload_output("scripts/seed.rb", "puts 1\n"), "Reloaded"
  end

  FOLDERS_NAMESPACE = Boto::Project.namespace_for(RELOAD_API)
  FOLDERS_PATHS_BOTOFILE = <<~BOTOFILE
    solution "#{SOLUTION_NAME}"
    project "#{RELOAD_API}", template: :webapi, paths: { models: "domain/models" }
  BOTOFILE

  # Each folder exists at boot: the watcher's patterns come from the folders that exist when the run starts.
  def reload_output(relative_path, source)
    out = StringIO.new
    err = StringIO.new
    Dir.mktmpdir do |root|
      dir = self.class.create_solution(root, [["webapi", RELOAD_API]])
      project_dir = File.join(dir, "apps", RELOAD_API)
      File.write(File.join(dir, "Botofile"), FOLDERS_PATHS_BOTOFILE)
      write_ping(dir, ping_source(1))
      %w[utils domain/models scripts].each { |folder| write_file(project_dir, "#{folder}/.keep", "") }
      script = lambda do |apps_by_port|
        ping_version(apps_by_port.fetch(3000))
        write_file(project_dir, relative_path, source)
        ping_version(apps_by_port.fetch(3000))
      end
      factory = ->(apps_by_port, host:, **) { ScriptedServer.new(apps_by_port, host: host, script: script) }

      Boto::CLI::Commands::Run.new([], out: out, err: err, cwd: dir, server_factory: factory, env: {}).call
    end
    out.string + err.string
  end

  def write_file(dir, relative_path, content)
    path = File.join(dir, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  def test_serves_servable_projects_in_order_on_consecutive_ports
    out = StringIO.new
    assert_equal 0, run_command([], out: out)

    assert_equal [3000, 3001], @server.apps_by_port.keys
    assert_equal HOST, @server.host
    assert_includes out.string, "Boto running (Ctrl-C to stop, reload on)"
    assert_includes out.string, "  #{WEBAPI}  http://127.0.0.1:3000\n"
    assert_includes out.string, "  #{BILLING}  http://127.0.0.1:3001\n"
    refute_includes out.string, LIBRARY
  end

  def test_telemetry_without_a_gateway_warns_once_in_development
    with_solution([["webapi", "telemetered"]]) do |dir|
      write_telemetry(dir, "telemetered")
      err = StringIO.new

      run_command([], cwd: dir, err: err)

      assert_equal 1, err.string.scan(Boto::CLI::Warnings::TelemetryGateway::MESSAGE).size
    end
  end

  def test_no_telemetry_warning_without_telemetry
    with_solution([["webapi", "plain"]]) do |dir|
      err = StringIO.new

      run_command([], cwd: dir, err: err)

      refute_includes err.string, "[boto] telemetry"
    end
  end

  # Appends to the template's plugins.rb, which keeps the :auth the development file merges into.
  def write_telemetry(dir, project)
    path = File.join(dir, "apps", project, "config", "plugins.rb")
    File.write(path, "Boto::Plugin.configure do |plugin|\n  plugin.use :telemetry\nend\n", mode: "a")
  end

  def test_each_port_answers_the_health_check
    run_command([])

    response = Rack::MockRequest.new(@server.apps_by_port.fetch(3000)).get("/health/live")
    assert_equal 200, response.status
    assert_equal %({"status":"ok"}), response.body
  end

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

  def run_monitored(argv, env: {})
    monitor_token = Boto::CLI::Server::MonitorToken.new(generator: -> { GENERATED_TOKEN })
    run_command(argv, env: env, monitor_token: monitor_token)
  end

  def project_env(port) = @server.apps_by_port.fetch(port).env

  def test_boto_host_sets_the_host_and_the_option_wins
    assert_equal 0, run_command([], env: { "BOTO_HOST" => "0.0.0.0" })
    assert_equal "0.0.0.0", @server.host

    assert_equal 0, run_command(%w[--host 127.0.0.2], env: { "BOTO_HOST" => "0.0.0.0" })
    assert_equal "127.0.0.2", @server.host

    assert_equal 0, run_command([], env: { "BOTO_HOST" => "" })
    assert_equal HOST, @server.host
  end

  def test_port_and_host_options_are_passed_to_the_server
    assert_equal 0, run_command(%w[--port 4000 --host 0.0.0.0])

    assert_equal [4000, 4001], @server.apps_by_port.keys
    assert_equal "0.0.0.0", @server.host
  end

  def test_runs_only_the_named_project
    assert_equal 0, run_command([BILLING])

    assert_equal [3000], @server.apps_by_port.keys
  end

  def test_library_project_cannot_be_served
    error = assert_raises(Boto::CLI::Error) { run_command([LIBRARY]) }
    assert_equal %(project "#{LIBRARY}" (library) cannot be served), error.message
  end

  def test_unknown_project_raises
    error = assert_raises(Boto::CLI::Error) { run_command(["ghost"]) }
    assert_equal %(unknown project "ghost"), error.message
  end

  def test_boto_project_is_the_default_project
    assert_equal 0, run_command([], env: { "BOTO_PROJECT" => BILLING })

    assert_equal [3000], @server.apps_by_port.keys
  end

  def test_project_argument_wins_over_boto_project
    out = StringIO.new
    assert_equal 0, run_command([WEBAPI], out: out, env: { "BOTO_PROJECT" => BILLING })

    assert_includes out.string, "  #{WEBAPI}  http://127.0.0.1:3000\n"
    refute_includes out.string, BILLING
  end

  def test_empty_boto_project_serves_the_solution
    assert_equal 0, run_command([], env: { "BOTO_PROJECT" => "" })

    assert_equal [3000, 3001], @server.apps_by_port.keys
  end

  def test_unknown_boto_project_raises
    error = assert_raises(Boto::CLI::Error) { run_command([], env: { "BOTO_PROJECT" => "ghost" }) }
    assert_equal %(unknown project "ghost" (from BOTO_PROJECT)), error.message
  end

  def test_invalid_option_raises
    error = assert_raises(Boto::CLI::Error) { run_command(["--bogus"]) }
    assert_includes error.message, "--bogus"
  end

  def test_more_than_one_project_raises_usage
    error = assert_raises(Boto::CLI::Error) { run_command([WEBAPI, BILLING]) }
    assert_equal "Usage: boto run [project] [--port N] [--host H]", error.message
  end

  def test_invalid_port_raises
    error = assert_raises(Boto::CLI::Error) { run_command(%w[--port 0]) }
    assert_equal %(invalid port "0"), error.message
  end

  def test_solution_without_servable_projects_raises
    Dir.mktmpdir do |root|
      dir = self.class.create_solution(root, [["library", LIBRARY]])

      error = assert_raises(Boto::CLI::Error) { run_command([], cwd: dir) }
      # The list comes from every http template in the bundle, so other gems may add names to it.
      assert_match(/\Ano servable projects \(.*\bwebapi\b.*\)\z/, error.message)
      refute_includes error.message, "library"
    end
  end

  def test_serves_a_project_from_an_http_gem_template
    with_template_gems({ "gemweb" => true }) do
      Dir.mktmpdir do |root|
        dir = self.class.create_solution(root, [["gemweb", "gemrun"]])

        assert_equal 0, run_command(["gemrun"], cwd: dir)
        assert_equal [3000], @server.apps_by_port.keys
      end
    end
  end

  def test_refuses_a_non_http_gem_template
    with_template_gems({ "gemjobs" => false }) do
      Dir.mktmpdir do |root|
        dir = self.class.create_solution(root, [["gemjobs", "gemrun"]])

        error = assert_raises(Boto::CLI::Error) { run_command(["gemrun"], cwd: dir) }
        assert_equal %(project "gemrun" (gemjobs) cannot be served), error.message
      end
    end
  end

  def test_invalid_template_declaration_exits_with_a_message
    # Built before the broken template is active: the shared solution must not depend on test order.
    solution = self.class.solution_dir
    template_gem = FakeTemplateGem.new
    template_gem.write_declaration("broken", %(Boto::Template.define(:broken) { |t| t.folder "nope" }\n))
    template_gem.activate
    err = StringIO.new

    status = Boto::CLI::Runner.new(out: StringIO.new, err: err, cwd: solution).run(%w[run])

    assert_equal 1, status
    assert_equal 1, err.string.lines.size
    assert_match(/\Aboto: .*folder must be one of apps, libs, workers/, err.string)
  ensure
    template_gem&.cleanup
  end

  def test_interrupt_stops_the_server_and_succeeds
    out = StringIO.new

    assert_equal 0, run_command([], out: out, server_class: InterruptedServer)
    assert_includes out.string, "Stopping"
  end

  def test_stopping_the_run_stops_the_plugins_of_its_apps
    LifecycleRecorder::EVENTS.clear
    Dir.mktmpdir do |root|
      dir = self.class.create_solution(root, [["webapi", LIFECYCLE]])
      declare_lifecycle_recorder(dir)

      assert_equal 0, run_command([], cwd: dir, server_class: InterruptedServer)
    end

    assert_equal %i[start stop], LifecycleRecorder::EVENTS
  end

  def test_first_signal_drains_with_the_timing_options
    out = StringIO.new

    assert_equal 0, run_command(%w[--shutdown-timeout 3 --drain-delay 0.5], out: out, server_class: TermServer)

    assert_includes out.string, "Stopping (draining up to 3 s)"
    assert_equal [{ delay: 0.5, timeout: 3.0, interrupted: false }], @server.drain_calls
  end

  def test_drain_defaults_to_no_delay_and_25_seconds
    run_command([], server_class: TermServer)

    assert_equal [{ delay: 0, timeout: 25, interrupted: false }], @server.drain_calls
  end

  def test_first_signal_stops_the_plugins_after_draining
    LifecycleRecorder::EVENTS.clear
    Dir.mktmpdir do |root|
      dir = self.class.create_solution(root, [["webapi", LIFECYCLE]])
      declare_lifecycle_recorder(dir)

      assert_equal 0, run_command([], cwd: dir, server_class: TermServer)
    end

    assert_equal %i[start stop], LifecycleRecorder::EVENTS
  end

  def test_development_serves_reloading_apps
    out = StringIO.new

    assert_equal 0, run_command([], out: out)

    assert @server.apps_by_port.values.all? { |app| app.is_a?(Boto::CLI::Server::ReloadingApp) }
    assert_includes out.string, "reload on"
  end

  def test_no_reload_option_serves_the_booted_apps
    out = StringIO.new

    assert_equal 0, run_command(%w[--no-reload], out: out)

    assert @server.apps_by_port.values.all? { |app| app.is_a?(Boto::App) }
    assert_includes out.string, "Boto running (Ctrl-C to stop)\n"
    refute_includes out.string, "reload on"
  end

  def test_production_serves_the_booted_apps_without_reload
    out = StringIO.new

    assert_equal 0, run_command([], out: out, env: { "BOTO_ENV" => "production", "API_TOKENS" => "t",
                                                      "DATABASE_URL" => "sqlite://db/production.sqlite3" })

    assert @server.apps_by_port.values.all? { |app| app.is_a?(Boto::App) }
    refute_includes out.string, "reload on"
  end

  def test_help_lists_no_reload
    out = StringIO.new
    runner = Boto::CLI::Runner.new(out: out, err: StringIO.new, cwd: self.class.solution_dir)

    assert_equal 0, runner.run(%w[help run])
    assert_includes out.string, "--no-reload"
  end

  def test_development_reload_serves_the_changed_endpoint
    responses = []
    Dir.mktmpdir do |root|
      dir = self.class.create_solution(root, [["webapi", RELOAD_API]])
      path = write_ping(dir, ping_source(1))
      script = lambda do |apps_by_port|
        responses << ping_version(apps_by_port.fetch(3000))
        write_ping(dir, ping_source(2))
        touch_future(path)
        responses << ping_version(apps_by_port.fetch(3000))
      end
      factory = ->(apps_by_port, host:, **) { ScriptedServer.new(apps_by_port, host: host, script: script) }

      Boto::CLI::Commands::Run.new([], out: StringIO.new, err: StringIO.new, cwd: dir,
                                       server_factory: factory, env: {}).call
    end

    assert_equal [1, 2], responses
  end

  def test_development_reload_rewrites_the_client_of_a_frontend
    events = []
    with_frontend_solution do |dir|
      env_file = File.join(dir, "apps", PEDIDOS, ".env")
      script = lambda do |apps_by_port|
        touch_future(env_file)
        Rack::MockRequest.new(apps_by_port.fetch(4101)).get("/")
      end
      factory = ->(apps_by_port, host:, **) { ScriptedServer.new(apps_by_port, host: host, script: script) }

      Boto::CLI::Commands::Run.new([PAINEL], out: StringIO.new, err: StringIO.new, cwd: dir, server_factory: factory,
                                             env: {}, client_sync_factory: ->(**) { FakeClientSync.new(events) },
                                             vite_factory: ->(**options) { FakeVite.new(events, options) }).call
    end

    assert_equal [[:client, PAINEL], [:spawn, PAINEL], [:client, PAINEL], [:stop, PAINEL]], events
  end

  def test_second_signal_during_the_drain_fails_and_marks_the_drain_interrupted
    out = StringIO.new

    assert_equal 1, run_command([], out: out, server_class: TermThenIntServer)

    assert_equal true, @server.drain_calls.last[:interrupted]
  end

  def test_development_serves_with_a_reactor_monitor
    run_command(%w[--no-reload])

    assert_kind_of Boto::CLI::Server::ReactorMonitor, @monitor
  end

  def test_production_serves_without_a_reactor_monitor
    run_command(%w[--no-reload], env: { "BOTO_ENV" => "production", "API_TOKENS" => "t",
                                        "DATABASE_URL" => "sqlite://db/production.sqlite3" })

    assert_nil @monitor
  end

  def test_invalid_shutdown_timeout_raises
    error = assert_raises(Boto::CLI::Error) { run_command(%w[--shutdown-timeout 0]) }
    assert_equal %(invalid shutdown timeout "0.0"), error.message
  end

  def test_negative_drain_delay_raises
    error = assert_raises(Boto::CLI::Error) { run_command(%w[--drain-delay=-1]) }
    assert_equal %(invalid drain delay "-1.0"), error.message
  end

  def test_invalid_processes_raises_even_with_reload
    error = assert_raises(Boto::CLI::Error) { run_command(%w[--processes 0]) }
    assert_equal %(invalid processes "0" (a positive integer or auto)), error.message
  end

  def test_processes_option_is_accepted_without_reload
    pools = []
    factory = InlineWorkerPool.factory(pools)

    assert_equal 0, run_command(%w[--no-reload --processes 2], worker_pool_factory: factory)
    assert_equal 0, run_command(%w[--no-reload --processes auto], worker_pool_factory: factory)
  end

  def test_one_process_serves_without_a_worker_pool
    pool_factory = ->(**) { flunk "one process must not use a worker pool" }

    assert_equal 0, run_command(%w[--no-reload --processes 1], worker_pool_factory: pool_factory)
    refute @server.bound
  end

  def test_several_processes_bind_then_stop_the_apps_and_start_them_in_the_worker
    LifecycleRecorder::EVENTS.clear
    pools = []
    out = StringIO.new
    Dir.mktmpdir do |root|
      dir = self.class.create_solution(root, [["webapi", LIFECYCLE]])
      declare_lifecycle_recorder(dir)

      status = run_command(%w[--no-reload --processes 2 --shutdown-timeout 3 --drain-delay 1], cwd: dir, out: out,
                           worker_pool_factory: InlineWorkerPool.factory(pools))
      assert_equal 0, status
    end

    assert @server.bound
    assert_includes out.string, "2 processes\n"
    assert_equal 1, pools.size
    assert_equal 2, pools.first.count
    assert_equal 9.0, pools.first.timeout
    assert_equal %i[start stop start stop], LifecycleRecorder::EVENTS
  end

  def test_gateway_serves_its_services_on_their_ports_and_a_free_one
    with_gateway_solution do |dir|
      assert_equal 0, run_command(%w[--no-reload], cwd: dir, free_port: free_ports(6001))

      gateway = @server.apps_by_port.fetch(3000)
      assert_equal [3000, 4101, 6001], @server.apps_by_port.keys.sort
      assert_equal 3000, gateway.port
      assert_equal({ CATALOG => 4101, USERS => 6001 }, gateway.services.transform_values(&:port))
      assert_same @server.apps_by_port.fetch(4101), gateway.services.fetch(CATALOG)
    end
  end

  def test_running_a_gateway_runs_its_services_too
    with_gateway_solution do |dir|
      assert_equal 0, run_command([GATEWAY], cwd: dir, free_port: free_ports(6001))

      assert_equal [3000, 4101, 6001], @server.apps_by_port.keys.sort
    end
  end

  def test_running_a_service_runs_only_it_on_the_base_port
    with_gateway_solution do |dir|
      assert_equal 0, run_command([USERS], cwd: dir)

      assert_equal [3000], @server.apps_by_port.keys
    end
  end

  def test_reload_serves_the_services_on_their_ports
    with_gateway_solution do |dir|
      assert_equal 0, run_command([], cwd: dir, free_port: free_ports(6001))

      assert_equal [3000, 4101, 6001], @server.apps_by_port.keys.sort
      health = Rack::MockRequest.new(@server.apps_by_port.fetch(4101)).get("/health/live")
      assert_equal 200, health.status
    end
  end

  def test_gateway_announces_its_services_and_the_panel
    out = StringIO.new
    lines = [
      "Gateway #{GATEWAY} on http://127.0.0.1:3000",
      "  #{CATALOG}  http://127.0.0.1:3000/#{CATALOG}   http://127.0.0.1:4101",
      "  #{USERS}     http://127.0.0.1:3000/#{USERS}      http://127.0.0.1:6001 (random)",
      "  panel     http://127.0.0.1:3000/_boto"
    ]
    with_gateway_solution do |dir|
      run_command([], cwd: dir, out: out, free_port: free_ports(6001))
    end

    assert_includes out.string, "#{lines.join("\n")}\n"
  end

  def test_the_process_and_the_root_env_do_not_set_a_project_port
    with_solution([["webapi", "rootenv"]]) do |dir|
      File.write(File.join(dir, ".env"), "PORT=5555\n")

      assert_equal 0, run_command(%w[--no-reload], cwd: dir, env: { "PORT" => "6666" })
      assert_equal [3000], @server.apps_by_port.keys
    end
  end

  def test_project_port_replaces_the_sequence_and_the_sequence_skips_it
    with_solution([["webapi", "alpha"], ["webapi", "beta"], ["webapi", "gamma"]]) do |dir|
      write_port(dir, "alpha", 3001)

      assert_equal 0, run_command(%w[--no-reload], cwd: dir)
      assert_equal [3000, 3001, 3002], @server.apps_by_port.keys.sort
      assert_equal 3001, @server.apps_by_port.fetch(3001).port
    end
  end

  def test_invalid_project_port_raises
    with_solution([["webapi", "alpha"]]) do |dir|
      write_port(dir, "alpha", "abc")

      error = assert_raises(Boto::CLI::Error) { run_command([], cwd: dir) }
      assert_equal %(alpha: invalid PORT "abc"), error.message
    end
  end

  def test_projects_sharing_a_fixed_port_raise
    with_solution([["webapi", CATALOG], ["webapi", USERS]]) do |dir|
      write_port(dir, CATALOG, 4101)
      write_port(dir, USERS, 4101)

      error = assert_raises(Boto::CLI::Error) { run_command([], cwd: dir) }
      assert_equal "#{CATALOG} and #{USERS} both use PORT 4101", error.message
    end
  end

  def test_gateway_port_counts_for_the_fixed_port_conflicts
    with_gateway_solution do |dir|
      error = assert_raises(Boto::CLI::Error) { run_command(%w[--port 4101], cwd: dir) }
      assert_equal "#{CATALOG} and #{GATEWAY} both use PORT 4101", error.message
    end
  end

  def test_named_service_takes_the_process_port_ahead_of_its_env
    with_solution([["webapi", CATALOG]]) do |dir|
      write_port(dir, CATALOG, 4200)

      assert_equal 0, run_command([CATALOG, "--no-reload"], cwd: dir, env: { "PORT" => "8080" })
      assert_equal [8080], @server.apps_by_port.keys
    end
  end

  def test_named_service_takes_the_env_port_without_a_process_port
    with_solution([["webapi", CATALOG]]) do |dir|
      write_port(dir, CATALOG, 4200)

      assert_equal 0, run_command([CATALOG, "--no-reload"], cwd: dir)
      assert_equal [4200], @server.apps_by_port.keys
    end
  end

  def test_named_service_without_any_port_takes_the_base_port
    assert_equal 0, run_command([BILLING], env: {})
    assert_equal [3000], @server.apps_by_port.keys
  end

  def test_explicit_port_beats_the_process_port_of_a_named_service
    with_solution([["webapi", CATALOG]]) do |dir|
      assert_equal 0, run_command([CATALOG, "--no-reload", "--port", "9000"], cwd: dir, env: { "PORT" => "8080" })
      assert_equal [9000], @server.apps_by_port.keys
    end
  end

  def test_process_port_zero_asks_a_free_port_for_a_named_service
    with_solution([["webapi", CATALOG]]) do |dir|
      assert_equal 0, run_command([CATALOG, "--no-reload"], cwd: dir, env: { "PORT" => "0" }, free_port: free_ports(6001))
      assert_equal [6001], @server.apps_by_port.keys
    end
  end

  def test_invalid_process_port_raises_for_a_named_service
    with_solution([["webapi", CATALOG]]) do |dir|
      error = assert_raises(Boto::CLI::Error) { run_command([CATALOG], cwd: dir, env: { "PORT" => "abc" }) }
      assert_equal %(#{CATALOG}: invalid PORT "abc"), error.message
    end
  end

  def test_gateway_ignores_the_process_port
    with_gateway_solution do |dir|
      assert_equal 0, run_command([GATEWAY], cwd: dir, env: { "PORT" => "8080" }, free_port: free_ports(6001))

      assert_equal [3000, 4101, 6001], @server.apps_by_port.keys.sort
    end
  end

  # As deployed: boto deploy prepare drops the gateway's refs, and the container hands it PORT.
  def test_gateway_without_refs_takes_the_process_port
    with_template_gems({ GATEWAY_TEMPLATE => true }, mounts_refs: [GATEWAY_TEMPLATE]) do
      with_solution([[GATEWAY_TEMPLATE, GATEWAY]]) do |dir|
        assert_equal 0, run_command([GATEWAY], cwd: dir, env: { "PORT" => "8080" })

        assert_equal [8080], @server.apps_by_port.keys
      end
    end
  end

  def test_gateway_runs_its_spa_with_the_base_path_hmr_port_and_proxy
    with_frontend_solution(gateway: true) do |dir|
      assert_equal 0, run_with_fakes([GATEWAY, "--no-reload"], cwd: dir, free_port: free_ports(6001))

      assert_equal 1, @vites.size
      vite = @vites.first
      assert_equal File.join(dir, "apps", PAINEL), vite.options[:dir]
      assert_equal 6001, vite.options[:port]
      assert_equal({ "BOTO_BASE_PATH" => "/painel/", "BOTO_HMR_PORT" => "6001",
                     "BOTO_PROXY" => %({"/pedidos":"http://127.0.0.1:4101"}) }, vite.options[:env])
      assert_equal [3000, 4101], @server.apps_by_port.keys.sort
    end
  end

  def test_named_frontend_runs_its_apis_and_serves_at_the_root
    with_frontend_solution do |dir|
      assert_equal 0, run_with_fakes([PAINEL, "--no-reload"], cwd: dir)

      assert_equal [4101], @server.apps_by_port.keys
      assert_equal 1, @vites.size
      assert_equal({ "BOTO_BASE_PATH" => "/", "BOTO_PROXY" => %({"/pedidos":"http://127.0.0.1:4101"}) },
                   @vites.first.options[:env])
    end
  end

  def test_frontend_client_is_written_before_vite_starts_and_stops_on_shutdown
    with_frontend_solution do |dir|
      run_with_fakes([PAINEL, "--no-reload"], cwd: dir)

      assert_equal [[:client, PAINEL], [:spawn, PAINEL], [:stop, PAINEL]], @events
    end
  end

  def test_frontend_that_fails_to_start_warns_and_the_apis_keep_running
    with_frontend_solution do |dir|
      err = StringIO.new
      start_error = Boto::CLI::Error.new("npm was not found")

      assert_equal 0, run_with_fakes([PAINEL, "--no-reload"], cwd: dir, err: err, start_error: start_error)

      assert_includes err.string, "boto run: painel did not start (npm was not found)"
      assert_equal [4101], @server.apps_by_port.keys
    end
  end

  def test_frontend_client_that_fails_to_generate_warns_and_vite_still_starts
    with_frontend_solution do |dir|
      err = StringIO.new

      run_with_fakes([PAINEL, "--no-reload"], cwd: dir, err: err, client_error: RuntimeError.new("boom"))

      assert_includes err.string, "client of painel was not generated (boom)"
      assert_equal 1, @vites.size
    end
  end

  def test_frontends_do_not_start_outside_development
    with_frontend_solution do |dir|
      err = StringIO.new
      production = { "BOTO_ENV" => "production", "API_TOKENS" => "t", "DATABASE_URL" => "sqlite://db/production.sqlite3" }

      run_with_fakes([PAINEL, "--no-reload"], cwd: dir, err: err, env: production)

      assert_empty @vites
      assert_empty @events
      assert_includes err.string, "painel not started: frontends need development and a single process"
    end
  end

  def test_frontends_do_not_start_with_several_processes
    with_frontend_solution do |dir|
      err = StringIO.new
      pools = []

      run_with_fakes([PAINEL, "--no-reload", "--processes", "2"], cwd: dir, err: err,
                     worker_pool_factory: InlineWorkerPool.factory(pools))

      assert_empty @vites
      assert_includes err.string, "painel not started: frontends need development and a single process"
    end
  end

  def test_frontend_with_plugins_runs_as_an_app_outside_development
    with_frontend_solution(plugins: true) do |dir|
      write_port(dir, PAINEL, 4201)
      err = StringIO.new
      production = { "BOTO_ENV" => "production", "API_TOKENS" => "t", "DATABASE_URL" => "sqlite://db/production.sqlite3" }

      assert_equal 0, run_with_fakes([PAINEL, "--no-reload"], cwd: dir, err: err, env: production)

      assert_empty @vites
      assert_equal [4201], @server.apps_by_port.keys
      assert_equal "<html>painel</html>", Rack::MockRequest.new(@server.apps_by_port.fetch(4201)).get("/").body
      refute_includes err.string, "frontends need development"
    end
  end

  def test_frontend_with_plugins_stays_on_vite_in_development
    with_frontend_solution(plugins: true) do |dir|
      assert_equal 0, run_with_fakes([PAINEL, "--no-reload"], cwd: dir)

      assert_equal [4101], @server.apps_by_port.keys
      assert_equal 1, @vites.size
    end
  end

  def test_frontend_runs_with_the_reloader_in_development
    with_frontend_solution(gateway: true) do |dir|
      assert_equal 0, run_with_fakes([GATEWAY], cwd: dir, free_port: free_ports(6001))

      assert_equal [3000, 4101], @server.apps_by_port.keys.sort
      assert_equal 1, @vites.size
    end
  end

  def test_frontend_without_refs_asks_for_an_api_or_npm_run_dev
    with_frontend_solution(refs: false) do |dir|
      error = assert_raises(Boto::CLI::Error) { run_with_fakes([PAINEL], cwd: dir) }

      assert_includes error.message, "painel has no API to serve"
      assert_includes error.message, "npm run dev"
    end
  end

  def test_solution_with_only_a_frontend_has_no_servable_projects
    with_solution([]) do |dir|
      add_spa(dir, refs: false)

      error = assert_raises(Boto::CLI::Error) { run_with_fakes([], cwd: dir) }

      assert_includes error.message, "no servable projects"
    end
  end

  def test_non_numeric_drain_delay_raises
    error = assert_raises(Boto::CLI::Error) { run_command(%w[--drain-delay soon]) }
    assert_includes error.message, "soon"
  end

  private

  # Appends to the template's config/app.rb, which already declares the security plugins.
  def declare_lifecycle_recorder(dir)
    path = File.join(dir, "apps", LIFECYCLE, "config", "app.rb")
    File.write(path, <<~RUBY, mode: "a")
      Boto.configure do |config|
        config.use Boto::CLI::RunCommandTest::LifecycleRecorder
      end
    RUBY
  end

  # Declares one template per entry ({ name => http }) in a fake gem whose files are the official webapi ones.
  # The names listed in mounts_refs are gateway templates.
  def with_template_gems(declarations, mounts_refs: [])
    self.class.solution_dir # built before the fake gems are active, so the order of the tests does not matter
    template_gem = FakeTemplateGem.new
    files = Boto::CLI::Generators::Base.official_dir("webapi")
    declarations.each do |name, http|
      template_gem.declare(name, http: http, files: files, mounts_refs: mounts_refs.include?(name))
    end
    template_gem.activate
    yield
  ensure
    template_gem&.cleanup
  end

  def run_command(argv, cwd: self.class.solution_dir, out: StringIO.new, err: StringIO.new, server_class: FakeServer,
                  env: {}, free_port: NO_FREE_PORT, worker_pool_factory: NO_WORKER_POOL, **factories)
    factory = lambda do |apps_by_port, host:, monitor: nil|
      @monitor = monitor
      @server = server_class.new(apps_by_port, host: host)
    end
    Boto::CLI::Commands::Run.new(argv, out: out, err: err, cwd: cwd, server_factory: factory, env: env,
                                       free_port: free_port, worker_pool_factory: worker_pool_factory, **factories).call
  end

  # The frontends get fakes: @events keeps the order of the client writes, the spawns and the stops.
  def run_with_fakes(argv, cwd:, err: StringIO.new, env: {}, free_port: NO_FREE_PORT, start_error: nil,
                     client_error: nil, worker_pool_factory: NO_WORKER_POOL)
    @events = []
    @vites = []
    vite_factory = lambda do |**options|
      FakeVite.new(@events, options, error: start_error).tap { |vite| @vites << vite }
    end
    run_command(argv, cwd: cwd, err: err, env: env, free_port: free_port, worker_pool_factory: worker_pool_factory,
                      client_sync_factory: ->(**) { FakeClientSync.new(@events, error: client_error) },
                      vite_factory: vite_factory)
  end

  # A webapi (PEDIDOS, on PORT 4101) and a spa that refs it; with gateway, a gateway mounts both.
  def with_frontend_solution(gateway: false, refs: true, plugins: false)
    with_template_gems({ GATEWAY_TEMPLATE => true }, mounts_refs: [GATEWAY_TEMPLATE]) do
      with_solution([["webapi", PEDIDOS]]) do |dir|
        write_port(dir, PEDIDOS, 4101)
        add_spa(dir, refs: refs, plugins: plugins)
        add_gateway(dir) if gateway
        yield dir
      end
    end
  end

  # Declared by hand: `boto add spa` is a task of its own. With plugins, the spa is an app that serves its dist/.
  def add_spa(dir, refs: true, plugins: false)
    FileUtils.mkdir_p(File.join(dir, "apps", PAINEL))
    refs_option = refs ? %(, refs: %w[#{PEDIDOS}]) : ""
    File.write(File.join(dir, "Botofile"), %(\nproject "#{PAINEL}", template: :spa#{refs_option}\n), mode: "a")
    return unless plugins

    write_file(File.join(dir, "apps", PAINEL), "config/plugins.rb", "Boto::Plugin.configure { |plugin| plugin.use :health }\n")
    write_file(File.join(dir, "apps", PAINEL), "dist/index.html", "<html>painel</html>")
  end

  def add_gateway(dir)
    Boto::CLI::Commands::Add.new([GATEWAY_TEMPLATE, GATEWAY], cwd: dir, out: StringIO.new, err: StringIO.new).call
    refer(dir, GATEWAY, PEDIDOS)
    refer(dir, GATEWAY, PAINEL)
  end

  def free_ports(*ports) = ->(_host) { ports.shift }

  def with_solution(projects)
    Dir.mktmpdir { |root| yield self.class.create_solution(root, projects) }
  end

  # The gateway mounts CATALOG (PORT=4101) and USERS (no PORT); both are services of GATEWAY.
  def with_gateway_solution
    templates = { GATEWAY_TEMPLATE => true, SERVICE_TEMPLATE => true }
    with_template_gems(templates, mounts_refs: [GATEWAY_TEMPLATE]) do
      with_solution([[GATEWAY_TEMPLATE, GATEWAY], [SERVICE_TEMPLATE, CATALOG], [SERVICE_TEMPLATE, USERS]]) do |dir|
        refer(dir, GATEWAY, CATALOG)
        refer(dir, GATEWAY, USERS)
        write_port(dir, CATALOG, 4101)
        yield dir
      end
    end
  end

  def refer(dir, project, ref)
    Boto::CLI::Commands::Ref.new([project, ref], out: StringIO.new, err: StringIO.new, cwd: dir).call
  end

  def write_port(dir, project, value)
    File.write(File.join(dir, "apps", project, ".env"), "PORT=#{value}\n")
  end

  def write_ping(dir, source)
    path = File.join(dir, "apps", RELOAD_API, "endpoints", "ping.rb")
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, source)
    path
  end

  # A future mtime makes the change visible without depending on the clock's resolution.
  def touch_future(path)
    time = Time.now + 5
    File.utime(time, time, path)
  end

  def ping_source(version)
    <<~RUBY
      class #{Boto::Project.namespace_for(RELOAD_API)}::Ping < Boto::Endpoint
        get "/ping"

        def call = { v: #{version} }
      end
    RUBY
  end

  def ping_version(app)
    response = Rack::MockRequest.new(app).get("/ping", "HTTP_AUTHORIZATION" => "Bearer #{DEV_TOKEN}")
    JSON.parse(response.body).fetch("v")
  end
end
