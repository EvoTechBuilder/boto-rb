# frozen_string_literal: true

require "optparse"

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
        PORT_VARIABLE = Server::RunPlan::PORT_VARIABLE
        VALID_PORTS = (1..65_535)
        DEFAULT_SHUTDOWN_TIMEOUT = 25
        DEFAULT_DRAIN_DELAY = 0
        DEFAULT_PROCESSES = "1"
        STOP_MESSAGE = "Stopping"
        SOLUTION_AT_MESSAGE = "Solution at %s"
        SECRET_KEY_WRITTEN_MESSAGE = "boto run: BOTO_SECRET_KEY written to %<path>s"
        OPTIONS = [
          Option.new(key: :port, flags: %w[--port], argument: "N", type: Integer,
                     description: "First port; each service gets the next one (default #{DEFAULT_PORT})"),
          Option.new(key: :host, flags: %w[--host], argument: "H",
                     description: "Host to bind (default BOTO_HOST or #{Boto::CLI::Server::DEFAULT_HOST})"),
          Option.new(key: :shutdown_timeout, flags: %w[--shutdown-timeout], argument: "N", type: Float,
                     description: "Seconds to wait for requests in flight on shutdown (default #{DEFAULT_SHUTDOWN_TIMEOUT})"),
          Option.new(key: :io_timeout, flags: %w[--io-timeout], argument: "N", type: Float,
                     description: "Seconds a client may stay silent before it is cut " \
                                  "(default BOTO_IO_TIMEOUT or #{Server::DEFAULT_IO_TIMEOUT})"),
          Option.new(key: :drain_delay, flags: %w[--drain-delay], argument: "N", type: Float,
                     description: "Seconds to keep serving after readiness turns 503 (default #{DEFAULT_DRAIN_DELAY})"),
          Option.new(key: :processes, flags: %w[--processes], argument: "N",
                     description: "Production processes: N, or auto for the CPU count (default #{DEFAULT_PROCESSES})"),
          Option.new(key: :reload, flags: %w[--no-reload], given: false,
                     description: "Do not reload code changes (reload is on in development)")
        ].freeze

        # The production collaborators (see Server::Defaults); a caller of the run passes its own to replace them.
        DEFAULT_SERVER_FACTORY = Server::Defaults::SERVER
        DEFAULT_WORKER_POOL_FACTORY = Server::Defaults::WORKER_POOL
        DEFAULT_CLIENT_SYNC_FACTORY = Server::Defaults::CLIENT_SYNC
        DEFAULT_VITE_FACTORY = Server::Defaults::VITE
        DEFAULT_MONITOR_TOKEN = Server::Defaults::MONITOR_TOKEN
        DEFAULT_FREE_PORT = Server::Defaults::FREE_PORT

        def initialize(argv, out:, err:, cwd:, server_factory: DEFAULT_SERVER_FACTORY, env: ENV,
                       free_port: DEFAULT_FREE_PORT, worker_pool_factory: DEFAULT_WORKER_POOL_FACTORY,
                       client_sync_factory: DEFAULT_CLIENT_SYNC_FACTORY, vite_factory: DEFAULT_VITE_FACTORY,
                       monitor_token: DEFAULT_MONITOR_TOKEN, invoked_from: nil)
          super(argv, out: out, err: err, cwd: cwd, env: env, invoked_from: invoked_from)
          @server_factory = server_factory
          @free_port = free_port
          @worker_pool_factory = worker_pool_factory
          @client_sync_factory = client_sync_factory
          @vite_factory = vite_factory
          @monitor_token = monitor_token
        end

        def call
          out.puts format(SOLUTION_AT_MESSAGE, cwd) if invoked_from != cwd
          process_env = env.to_h.dup.freeze
          options = parse_options
          plan = solution
          env_name = environment_name
          Server::ManagementUiWarning.new(root: cwd, err: err).call(plan, env_name:) if env_name == DEFAULT_ENV
          projects = run_plan.select_projects(plan, options)
          assignment = run_plan.assign_ports(projects, options)
          reloading = reload?(options, env_name)
          options = options.merge(processes: resolve_processes(options, reloading))
          write_secret_keys(projects, options, env_name)
          companions = companion_apps(options, env_name)
          process_env = monitor_process_env(process_env, projects, options, env_name)
          process_env = process_env.merge(Server::CompanionEnv.variables(companions.ports(assignment), options[:host]))
                                   .freeze
          runtime = if reloading
                      regenerate = ->(fresh) { regenerate_clients(fresh, runtime, assignment, options, env_name) }
                      reload_setup.build_reloader(plan, assignment.ports, env_name, process_env,
                                                  after_reload: regenerate)
                    else
                      Boto::Boot.new(plan, root: cwd, env: env, process_env: process_env, ports: assignment.ports)
                    end
          serve(plan, runtime, assignment, options, env_name: env_name, reloading: reloading, companions: companions)
        ensure
          # Releases the Zeitwerk loaders so the same solution can be booted again in this process.
          runtime&.shutdown
        end

        private

        attr_reader :server_factory, :free_port, :worker_pool_factory, :client_sync_factory, :vite_factory,
                    :monitor_token

        # Development outside loopback gets a monitor token in the process values, which every project's env reads
        # before its own .env. The sources are read here so a token already set in a .env is kept.
        def monitor_process_env(process_env, projects, options, env_name)
          return process_env unless env_name == DEFAULT_ENV

          sources = [process_env, Boto::Env::Files.read(cwd, env_name: env_name),
                     *projects.map { Boto::Env::Files.read(File.join(cwd, it.path), env_name: env_name) }]
          process_env.merge(monitor_token.variables(host: options[:host], sources: sources)).freeze
        end

        def parse_options
          options = default_options
          positional = option_parser(options).parse(argv)
          raise Error, USAGE if positional.size > 1

          validate_options(options)
          options.merge(project: positional.first || default_project, project_explicit: !positional.empty?,
                        io_timeout: Server.resolve_io_timeout(option: options[:io_timeout], env: env))
        rescue OptionParser::ParseError => e
          raise Error, e.message
        end

        def default_options
          { port: nil, host: default_host,
            shutdown_timeout: DEFAULT_SHUTDOWN_TIMEOUT, drain_delay: DEFAULT_DRAIN_DELAY, processes: nil, reload: true }
        end

        def default_host
          host = env[HOST_VARIABLE]
          host.nil? || host.empty? ? Boto::CLI::Server::DEFAULT_HOST : host
        end

        # Reload is a development convenience; other environments always boot the solution once.
        def reload?(options, env_name)
          options[:reload] && env_name == DEFAULT_ENV
        end

        def resolve_processes(options, reloading)
          Server::ProcessCount.resolve(option: options[:processes], env: env, reloading: reloading,
                                       default: DEFAULT_PROCESSES)
        end

        def validate_options(options)
          raise Error, %(invalid port "#{options[:port]}") if options[:port] && !VALID_PORTS.cover?(options[:port])

          Server::ServiceLoop.check_shutdown!(shutdown_timeout: options[:shutdown_timeout],
                                              drain_delay: options[:drain_delay])
        end

        def environment_name = env.fetch(ENV_VARIABLE, DEFAULT_ENV)

        def run_plan
          Server::RunPlan.new(cwd: cwd, env: env, env_name: environment_name,
                              development: environment_name == DEFAULT_ENV,
                              free_port: free_port, default_port: DEFAULT_PORT)
        end

        def reload_setup
          Server::ReloadSetup.new(cwd: cwd, out: out, err: err, env: env, load_solution: -> { solution })
        end

        # Exit status 1 when a second signal cut the drain short, 0 otherwise. boot.shutdown still runs (ensure).
        # The frontends start with the server run and stop in ensure, so the Vite servers outlive neither the run.
        def serve(plan, runtime, assignment, options, env_name:, reloading:, companions:)
          out.sync = true if out.respond_to?(:sync=) # the banner and the request logs reach a pipe as they happen
          ruby_ports = run_plan.ruby_ports(plan, assignment.ports)
          apps_by_port = Server::PortApps.build(runtime, ruby_ports, env_name: env_name, reloading: reloading)
          served = companions.call(solution: plan, assignment: assignment, ruby_ports: ruby_ports,
                                   apps_by_port: apps_by_port, env_name: env_name,
                                   frontends: companion_frontends(plan, assignment, options, env_name, companions))
          apps_by_port = apps_by_port.merge(served.apps_by_port)
          companions.start(served)
          frontends = frontend_setup(options).runner(plan, runtime, assignment, companions: served.ports,
                                                                                names: run_plan.frontend_names(plan, assignment.ports),
                                                                                enabled: development_single_process?(options, env_name))
          frontends.prepare
          jobs = job_placement(apps_by_port, options, env_name)
          jobs.prepare
          Server::RunBanner.new(out: out).call(assignment, host: options[:host], reloading: reloading,
                                                           processes: options[:processes],
                                                           frontends: run_plan.frontend_names(plan, assignment.ports),
                                                           companions: served.ports)
          server = server_factory.call(apps_by_port, host: options[:host], monitor: reactor_monitor(env_name),
                                                     io_timeout: options[:io_timeout], background: jobs.inline)
          service = service_loop(server, options)
          if jobs.workers?(options[:processes])
            return service.run_workers(count: options[:processes], apps: apps_by_port.values, jobs: jobs.own) do
              frontends.start
            end
          end

          # The listeners open inside server.run, so the frontends start just before it: ensure stops them if it fails.
          frontends.start
          service.run
        rescue Interrupt
          out.puts STOP_MESSAGE
          SUCCESS
        ensure
          frontends&.stop
          companions.stop(served)
        end

        # After a reload the clients are written from the reloaded solution (its own sync), again with a warning on failure.
        def regenerate_clients(solution, runtime, assignment, options, env_name)
          frontend_setup(options).regenerate(solution, runtime, assignment,
                                             names: run_plan.frontend_names(solution, assignment.ports),
                                             enabled: development_single_process?(options, env_name))
        end

        def frontend_setup(options)
          Server::FrontendSetup.new(root: cwd, host: options[:host], env: env, path: env.fetch("PATH", ""), err: err,
                                    client_sync_factory: client_sync_factory, vite_factory: vite_factory)
        end

        def job_placement(apps_by_port, options, env_name)
          Server::JobPlacement.new(apps: apps_by_port.values, out: out,
                                   single_process: development_single_process?(options, env_name))
        end

        # Vite and the web keys run only in development with one process: the reloading solution exists only there.
        def development_single_process?(options, env_name)
          env_name == DEFAULT_ENV && options[:processes] <= Server::ProcessCount::SINGLE
        end

        # A web project keeps one BOTO_SECRET_KEY across runs, so its snapshots survive a reload and a restart.
        def write_secret_keys(projects, options, env_name)
          return unless development_single_process?(options, env_name)

          Server::SecretKeyFile.new(env_name:, process_env: env).write_projects(projects, root: cwd).each do |path|
            out.puts format(SECRET_KEY_WRITTEN_MESSAGE, path: path)
          end
        end

        # Only development warns: a blocked reactor is a bug there, and production runs stay quiet.
        def reactor_monitor(env_name)
          Server::ReactorMonitor.new(err: err) if env_name == DEFAULT_ENV
        end

        def service_loop(server, options)
          Server::ServiceLoop.new(server: server, shutdown_timeout: options[:shutdown_timeout],
                                  drain_delay: options[:drain_delay], out: out, err: err,
                                  worker_pool_factory: worker_pool_factory)
        end

        # Companions join only the whole solution in development with one process (the frontends rule, here too); their
        # files load only then, so a broken one never stops a production run.
        def companion_apps(options, env_name)
          enabled = options[:project].nil? && development_single_process?(options, env_name)
          definitions = enabled ? Companion.all : []
          Server::CompanionApps.new(definitions:, env: env, free_port: free_port, host: options[:host], enabled:)
        end

        # Read only when a companion runs: the spas' browser routes come from their config, not from a Boto::App.
        def companion_frontends(plan, assignment, options, env_name, companions)
          return {} if companions.ports(assignment).empty?

          frontend_setup(options).companion_configurations(plan, assignment,
                                                           names: run_plan.frontend_names(plan, assignment.ports),
                                                           env_name: env_name)
        end
      end
    end
  end
end
