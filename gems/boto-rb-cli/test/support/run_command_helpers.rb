# frozen_string_literal: true

require "fileutils"
require "json"
require "rack/mock"
require "stringio"
require "support/fake_template_gem"
require "support/run_command_fakes"
require "tmpdir"

# Shared by the run command tests: the solution builder and the request helpers, plus the fakes.
module RunCommandHelpers
  include RunCommandFakes

  def self.included(base)
    base.extend(SolutionBuilder)
  end

  module SolutionBuilder
    # Booting loads the projects with Zeitwerk, so the shared solution is built once for this class.
    def solution_dir
      @solution_dir ||= create_solution(Dir.mktmpdir, [["library", LIBRARY], ["webapi", WEBAPI], ["webapi", BILLING]])
                        .tap { |dir| Minitest.after_run { FileUtils.remove_entry(File.dirname(dir)) } }
    end

    def create_solution(root, projects)
      quiet = { out: StringIO.new, err: StringIO.new }
      Boto::CLI::Commands::New.new([SOLUTION_NAME], cwd: root, **quiet).call
      dir = File.join(root, SOLUTION_NAME)
      projects.each { |template, name| Boto::CLI::Commands::Add.new([template, name], cwd: dir, **quiet).call }
      dir
    end
  end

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
      %w[src/utils domain/models scripts].each { |folder| write_file(project_dir, "#{folder}/.keep", "") }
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

  # Appends to the template's plugins.rb, which keeps the :auth the development file merges into.
  def write_telemetry(dir, project)
    path = File.join(dir, "apps", project, "config", "plugins.rb")
    File.write(path, "Boto::Plugin.configure do |plugin|\n  plugin.use :telemetry\nend\n", mode: "a")
  end

  def run_monitored(argv, env: {})
    monitor_token = Boto::CLI::Server::MonitorToken.new(generator: -> { GENERATED_TOKEN })
    run_command(argv, env: env, monitor_token: monitor_token)
  end

  def project_env(port) = @server.apps_by_port.fetch(port).env

  private

  # Appends to the template's config/plugins.rb, which already declares the security plugins.
  def declare_lifecycle_recorder(dir)
    path = File.join(dir, "apps", LIFECYCLE, "config", "plugins.rb")
    File.write(path, <<~RUBY, mode: "a")
      Boto::Plugin.configure do |plugin|
        plugin.use RunCommandFakes::LifecycleRecorder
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
    factory = lambda do |apps_by_port, host:, monitor: nil, io_timeout: nil, **|
      @monitor = monitor
      @io_timeout = io_timeout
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

    write_file(File.join(dir, "apps", PAINEL), "config/plugins.rb",
               "Boto::Plugin.configure { |plugin| plugin.use :health }\n")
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
    path = File.join(dir, "apps", RELOAD_API, "src", "endpoints", "ping.rb")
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
