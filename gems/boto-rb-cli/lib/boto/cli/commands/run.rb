# frozen_string_literal: true

require "optparse"
require "socket"
require "stringio"

module Boto
  module CLI
    module Commands
      class Run < Command
        SUMMARY = "Run the solution's services in one process"
        USAGE = "Usage: boto run [project] [--port N] [--host H]"
        POSITION = 7
        DEFAULT_PORT = 3000
        # --host wins over it; the dev container sets it to 0.0.0.0, so its forwarded ports reach the server.
        HOST_VARIABLE = "BOTO_HOST"
        DEFAULT_ENV = "development"
        ENV_VARIABLE = "BOTO_ENV"
        VALID_PORTS = (1..65_535)
        DEFAULT_SHUTDOWN_TIMEOUT = 25
        DEFAULT_DRAIN_DELAY = 0
        DEFAULT_PROCESSES = "1"
        STOP_MESSAGE = "Stopping"
        DRAIN_MESSAGE = "Stopping (draining up to %g s)"
        RUNNING_MESSAGE = "Boto running (Ctrl-C to stop)"
        RUNNING_RELOAD_MESSAGE = "Boto running (Ctrl-C to stop, reload on)"
        GEMFILE = "Gemfile"
        GEMFILE_LOCK = "Gemfile.lock"
        CONFIG_FOLDER = "config"
        RUBY_TREE = "**/*.rb"
        ENV_FILES_GLOB = ".env*"
        PORT_VARIABLE = "PORT"
        OPTIONS = [
          Option.new(key: :port, flags: %w[--port], argument: "N", type: Integer,
                     description: "First port; each service gets the next one (default #{DEFAULT_PORT})"),
          Option.new(key: :host, flags: %w[--host], argument: "H",
                     description: "Host to bind (default BOTO_HOST or #{Boto::CLI::Server::DEFAULT_HOST})"),
          Option.new(key: :shutdown_timeout, flags: %w[--shutdown-timeout], argument: "N", type: Float,
                     description: "Seconds to wait for requests in flight on shutdown (default #{DEFAULT_SHUTDOWN_TIMEOUT})"),
          Option.new(key: :drain_delay, flags: %w[--drain-delay], argument: "N", type: Float,
                     description: "Seconds to keep serving after readiness turns 503 (default #{DEFAULT_DRAIN_DELAY})"),
          Option.new(key: :processes, flags: %w[--processes], argument: "N",
                     description: "Production processes: N, or auto for the CPU count (default #{DEFAULT_PROCESSES})"),
          Option.new(key: :reload, flags: %w[--no-reload], given: false,
                     description: "Do not reload code changes (reload is on in development)")
        ].freeze

        DEFAULT_SERVER_FACTORY = ->(apps_by_port, host:, monitor: nil) do
          Boto::CLI::Server.new(apps_by_port, host:, monitor:)
        end
        DEFAULT_WORKER_POOL_FACTORY = ->(count:, timeout:, err:) { Boto::CLI::WorkerPool.new(count:, timeout:, err:) }
        DEFAULT_CLIENT_SYNC_FACTORY = lambda do |root:, solution:, err:, apps:|
          FrontendClientSync.new(root:, solution:, err:, apps:)
        end
        DEFAULT_VITE_FACTORY = ->(**options) { ViteProcess.new(**options) }
        NO_API_MESSAGE = "%<name>s has no API to serve: add refs to it, or run `npm run dev` in %<path>s"
        # Time the supervisor allows the workers beyond their drain, before it kills them.
        EXIT_MARGIN = 5
        PROCESSES_MESSAGE = "%d processes"
        # shortcut: the port is free when picked, not when bound; another process could take it in between (rare in dev, the boot then fails).
        DEFAULT_FREE_PORT = ->(host) { TCPServer.open(host, 0) { |server| server.addr[1] } }

        def initialize(argv, out:, err:, cwd:, server_factory: DEFAULT_SERVER_FACTORY, env: ENV,
                       free_port: DEFAULT_FREE_PORT, worker_pool_factory: DEFAULT_WORKER_POOL_FACTORY,
                       client_sync_factory: DEFAULT_CLIENT_SYNC_FACTORY, vite_factory: DEFAULT_VITE_FACTORY)
          super(argv, out: out, err: err, cwd: cwd, env: env)
          @server_factory = server_factory
          @free_port = free_port
          @worker_pool_factory = worker_pool_factory
          @client_sync_factory = client_sync_factory
          @vite_factory = vite_factory
        end

        def call
          process_env = env.to_h.dup.freeze
          options = parse_options
          plan = solution
          env_name = env.fetch(ENV_VARIABLE, DEFAULT_ENV)
          warn_without_gateway(plan) if env_name == DEFAULT_ENV
          assignment = assign_ports(select_projects(plan, options), options, env_name)
          reloading = reload?(options, env_name)
          options = options.merge(processes: resolve_processes(options, reloading))
          runtime = if reloading
                      regenerate = ->(fresh) { regenerate_clients(fresh, runtime, assignment, options, env_name) }
                      build_reloader(plan, assignment.ports, env_name, process_env, after_reload: regenerate)
                    else
                      Boto::Boot.new(plan, root: cwd, env: env, ports: assignment.ports)
                    end
          serve(plan, runtime, assignment, options, env_name: env_name, reloading: reloading)
        ensure
          # Releases the Zeitwerk loaders so the same solution can be booted again in this process.
          runtime&.shutdown
        end

        private

        attr_reader :server_factory, :free_port, :worker_pool_factory, :client_sync_factory, :vite_factory

        def parse_options
          options = default_options
          positional = option_parser(options).parse(argv)
          raise Error, USAGE if positional.size > 1

          validate_options(options)
          options.merge(project: positional.first || default_project, project_explicit: !positional.empty?)
        rescue OptionParser::ParseError => error
          raise Error, error.message
        end

        def default_options
          { port: nil, host: default_host,
            shutdown_timeout: DEFAULT_SHUTDOWN_TIMEOUT, drain_delay: DEFAULT_DRAIN_DELAY, processes: nil, reload: true }
        end

        def default_host
          host = env[HOST_VARIABLE]
          host.nil? || host.empty? ? Boto::CLI::Server::DEFAULT_HOST : host
        end

        def warn_without_gateway(plan)
          boot = Boto::Boot.new(plan, root: cwd, warn_output: StringIO.new)
          configuration_for = ->(name) { boot.configuration(name, env_name: DEFAULT_ENV) }
          TelemetryGatewayWarning.new(plan: plan, configuration_for: configuration_for).warnings.each { err.puts _1 }
        end

        # Reload is a development convenience; other environments always boot the solution once.
        def reload?(options, env_name)
          options[:reload] && env_name == DEFAULT_ENV
        end

        def resolve_processes(options, reloading)
          ProcessCount.resolve(option: options[:processes], env: env, reloading: reloading, default: DEFAULT_PROCESSES)
        end

        def validate_options(options)
          raise Error, %(invalid port "#{options[:port]}") if options[:port] && !VALID_PORTS.cover?(options[:port])
          unless options[:shutdown_timeout].positive?
            raise Error, %(invalid shutdown timeout "#{options[:shutdown_timeout]}")
          end
          raise Error, %(invalid drain delay "#{options[:drain_delay]}") if options[:drain_delay].negative?
        end

        def select_projects(plan, options)
          return named_projects(plan, options[:project], explicit: options[:project_explicit]) if options[:project]

          servable = plan.topological_order.select { |project| servable?(project) }
          raise Error, "no servable projects (#{http_template_names.join(", ")})" if servable.none? { ruby_app?(_1) }

          servable
        end

        # A gateway runs with the refs it mounts, a frontend with the APIs it refs; any other project runs alone.
        def named_projects(plan, name, explicit:)
          project = named_project(plan, name, explicit: explicit)
          return [project] unless Boto::Templates.mounts_refs?(project.template) || frontend?(project)

          names = [project.name, *project.refs]
          selected = plan.topological_order.select { |candidate| names.include?(candidate.name) }
          return selected if selected.any? { ruby_app?(_1) }

          raise Error, format(NO_API_MESSAGE, name: project.name, path: project.path)
        end

        def named_project(plan, name, explicit:)
          project = plan.projects.find { |declared| declared.name == name }
          raise Error, self.class.unknown_project_message(name, explicit: explicit) unless project
          raise Error, %(project "#{name}" (#{project.template}) cannot be served) unless servable?(project)

          project
        end

        def servable?(project)
          ruby_app?(project) || frontend?(project)
        end

        # Served by a Ruby process, one Boot app per port.
        def ruby_app?(project)
          Boto::Templates.http?(project.template)
        end

        def frontend?(project)
          Boto::Templates.frontend?(project.template)
        end

        def frontend_names(plan, ports)
          plan.projects.filter_map { |project| project.name if ports.key?(project.name) && frontend?(project) }
        end

        def ruby_ports(plan, ports)
          frontends = frontend_names(plan, ports)
          ports.reject { |name, _port| frontends.include?(name) }
        end

        def assign_ports(projects, options, env_name)
          solo = options[:project] && projects.one?
          entries = projects.map { |project| port_entry(project, options, env_name, solo: solo) }
          base_port = options[:port] || DEFAULT_PORT
          PortPlan.new(entries: entries, base_port: base_port, host: options[:host], free_port: free_port).call
        end

        # Only the project's own .env files count, except for a lone named project (a service, or a gateway deployed
        # without its refs): a PORT from the process or the root .env would otherwise hit every project.
        def port_entry(project, options, env_name, solo:)
          gateway = Boto::Templates.mounts_refs?(project.template)
          declared = (solo && service_port(options)) || env_port(project, env_name)
          PortPlan::Entry.new(name: project.name, refs: project.refs, declared_port: declared, gateway: gateway)
        end

        # --port and the process PORT beat the service's own .env.
        def service_port(options)
          options[:port]&.to_s || env[PORT_VARIABLE]
        end

        def env_port(project, env_name)
          Boto::Env::Files.read(File.join(cwd, project.path), env_name: env_name)[PORT_VARIABLE]
        end

        # Exit status 1 when a second signal cut the drain short, 0 otherwise. boot.shutdown still runs (ensure).
        # The frontends start with the server run and stop in ensure, so the Vite servers outlive neither the run.
        def serve(plan, runtime, assignment, options, env_name:, reloading:)
          apps_by_port = build_apps(runtime, ruby_ports(plan, assignment.ports),
                                    env_name: env_name, reloading: reloading)
          frontends = frontend_runner(plan, runtime, assignment, options, env_name)
          frontends.prepare
          announce(assignment, options[:host], env_name: env_name, reloading: reloading,
                                               processes: options[:processes],
                                               frontends: frontend_names(plan, assignment.ports))
          server = server_factory.call(apps_by_port, host: options[:host], monitor: reactor_monitor(env_name))
          return serve_processes(server, apps_by_port, options, frontends) if options[:processes] > ProcessCount::SINGLE

          # The listeners open inside server.run, so the frontends start just before it: ensure stops them if it fails.
          frontends.start
          signals = Boto::CLI::ShutdownSignal.new
          signals.install { server.run { drain_on_signal(server, signals, options) } }
          signals.repeated? ? FAILURE : SUCCESS
        rescue Interrupt
          out.puts STOP_MESSAGE
          SUCCESS
        ensure
          frontends&.stop
        end

        # After a reload the clients are written from the reloaded solution (its own sync), again with a warning on failure.
        def regenerate_clients(solution, runtime, assignment, options, env_name)
          names = frontend_names(solution, assignment.ports).select { |name| refs_declared?(solution, name) }
          frontend_runner(solution, runtime, assignment, options, env_name, names: names).prepare
        end

        # A frontend whose API was removed from the Botofile has nothing to generate its client from.
        def refs_declared?(solution, name)
          declared = solution.projects.map(&:name)
          solution.project(name).refs.all? { |ref| declared.include?(ref) }
        end

        def frontend_runner(plan, runtime, assignment, options, env_name, names: frontend_names(plan, assignment.ports))
          FrontendRunner.new(
            plan: plan, names: names, ports: assignment.ports,
            gateways: assignment.gateways, root: cwd, host: options[:host], path: env.fetch("PATH", ""), err: err,
            enabled: frontends_allowed?(options, env_name),
            client_sync: client_sync_factory.call(root: cwd, solution: plan, err: err, apps: runtime),
            vite_factory: vite_factory
          )
        end

        # Vite runs only in development with one process: the reloading solution and its proxy exist only there.
        def frontends_allowed?(options, env_name)
          env_name == DEFAULT_ENV && options[:processes] <= ProcessCount::SINGLE
        end

        # Only development warns: a blocked reactor is a bug there, and production runs stay quiet.
        def reactor_monitor(env_name)
          ReactorMonitor.new(err: err) if env_name == DEFAULT_ENV
        end

        # The listeners are bound before the fork, so every worker inherits them. Connections never cross the fork:
        # the parent stops its apps and each worker starts its own.
        def serve_processes(server, apps_by_port, options, frontends)
          server.bind
          apps_by_port.each_value(&:stop)
          frontends.start
          pool = worker_pool_factory.call(count: options[:processes], timeout: worker_timeout(options), err: err)
          pool.run { serve_worker(server, apps_by_port, options) }
        end

        # The worker takes only TERM: a terminal Ctrl-C reaches the whole group, and the supervisor passes TERM on.
        # Handling INT too would count one stop as two and cut the drain short.
        def serve_worker(server, apps_by_port, options)
          trap("INT", "IGNORE")
          apps_by_port.each_value(&:start)
          signals = Boto::CLI::ShutdownSignal.new(signals: %w[TERM])
          signals.install { server.run { drain_on_signal(server, signals, options) } }
          signals.repeated? ? FAILURE : SUCCESS
        ensure
          apps_by_port.each_value(&:stop)
        end

        def worker_timeout(options)
          options[:shutdown_timeout] + options[:drain_delay] + EXIT_MARGIN
        end

        def drain_on_signal(server, signals, options)
          signals.wait
          out.puts format(DRAIN_MESSAGE, options[:shutdown_timeout])
          server.drain(delay: options[:drain_delay], timeout: options[:shutdown_timeout],
                       interrupted: -> { signals.repeated? })
        end

        # With reload, each port gets a ReloadingApp that follows the Reloader's current app.
        def build_apps(runtime, ports, env_name:, reloading:)
          return ports.to_h { |_name, port| [port, runtime.app_for(port)] } if reloading

          ports.to_h { |name, port| [port, runtime.app(name, env_name: env_name)] }
        end

        def build_reloader(plan, ports, env_name, process_env, after_reload:)
          Boto::CLI::Reloader.new(
            root: cwd, ports: ports, env_name: env_name, out: out, err: err,
            load_solution: -> { solution },
            watcher: Boto::CLI::FileWatcher.new(code_patterns(plan)),
            manifest_watchers: manifest_watchers, env: env, process_env: process_env, after_reload: after_reload
          )
        end

        def code_patterns(plan)
          plan.projects.flat_map do |project|
            dir = File.join(cwd, project.path)
            [*code_globs(project, dir), File.join(dir, CONFIG_FOLDER, RUBY_TREE), File.join(dir, ENV_FILES_GLOB)]
          end
        end

        # The loaded top-level folders, plus the folder of each kind even before it exists, so a schemas/ created
        # while boto run is up is watched. An ignore: nested under a loaded folder is still watched (at most a reload).
        def code_globs(project, dir)
          layout = Boto::ProjectLayout.new(project, dir: dir)
          folders = layout.source_dirs + Boto::ProjectLayout::CODE_KINDS.map { layout.folder(_1) }
          folders.uniq.map { File.join(dir, _1, RUBY_TREE) }
        end

        def manifest_watchers
          { BOTOFILE_NAME => manifest_watcher(BOTOFILE_NAME),
            GEMFILE => manifest_watcher(GEMFILE, GEMFILE_LOCK),
            Boto::CLI::Reloader::SOLUTION_ENV => manifest_watcher(ENV_FILES_GLOB) }
        end

        def manifest_watcher(*names)
          Boto::CLI::FileWatcher.new(names.map { |name| File.join(cwd, name) })
        end

        def announce(assignment, host, env_name:, reloading:, processes:, frontends:)
          out.puts(reloading ? RUNNING_RELOAD_MESSAGE : RUNNING_MESSAGE)
          out.puts format(PROCESSES_MESSAGE, processes) if processes > ProcessCount::SINGLE
          PortAnnouncement.new(assignment, host: host, development: env_name == DEFAULT_ENV,
                                           frontends: frontends).lines.each do |line|
            out.puts line
          end
        end
      end
    end
  end
end
