# frozen_string_literal: true

module Boto
  module CLI
    module Commands
      class Deploy < Command
        SUMMARY = "Prepare and run a service for production"
        USAGE = "Usage: boto deploy [--shutdown-timeout N] [--drain-delay N]\n" \
                "       boto deploy prepare <project> --out DIR"
        POSITION = 14
        PREPARE = "prepare"
        DEPLOY_HOST = "0.0.0.0"
        PRODUCTION_ENV = "production"
        SERVICE_OPTION_KEYS = %i[shutdown_timeout drain_delay processes].freeze
        DEFAULT_PROCESSES = "auto"
        OPTIONS = [
          Option.new(key: :out, flags: %w[--out], argument: "DIR",
                     description: "Directory of the reduced solution, outside the solution (prepare)"),
          *Run::OPTIONS.select { |option| SERVICE_OPTION_KEYS.include?(option.key) }
        ].freeze
        NO_SERVICE_MESSAGE = "no service to deploy in this solution: build it with `boto deploy prepare <project>`"
        SERVICES_MESSAGE = "this solution has %<count>d services (%<names>s); " \
                           "build the image with `boto deploy prepare <project>`"
        DIST_DIR = "dist"
        SITE_BASE = "/"

        def initialize(argv, out:, err:, cwd:, process_runner: DeployPreparation::DEFAULT_PROCESS_RUNNER,
                       server_factory: Run::DEFAULT_SERVER_FACTORY,
                       worker_pool_factory: Run::DEFAULT_WORKER_POOL_FACTORY, env: ENV)
          super(argv, out: out, err: err, cwd: cwd, env: env)
          @process_runner = process_runner
          @server_factory = server_factory
          @worker_pool_factory = worker_pool_factory
        end

        def call
          subcommand, *rest = argv
          return prepare(rest) if subcommand == PREPARE

          serve(argv)
        end

        private

        attr_reader :process_runner, :server_factory, :worker_pool_factory

        def prepare(args)
          DeployPreparation.new(args, out: out, err: err, cwd: cwd, process_runner: process_runner,
                                      load_solution: -> { solution }, default_project: default_project).call
        end

        def serve(args)
          options = parse_serve(args)
          project = service_project(solution)
          return serve_frontend(project, options) if Boto::Templates.frontend?(project.template)

          Run.new(run_argv(project.name, options), out: out, err: err, cwd: cwd,
                                                    server_factory: server_factory,
                                                    worker_pool_factory: worker_pool_factory, env: deploy_env).call
        end

        def parse_serve(args)
          values = {}
          positional = option_parser(values).parse(args)
          raise Error, USAGE unless positional.empty? && !values.key?(:out)

          values
        rescue OptionParser::ParseError => error
          raise Error, error.message
        end

        def service_project(plan)
          services = plan.projects.select { |project| servable?(project) }
          return services.first if services.one?
          raise Error, NO_SERVICE_MESSAGE if services.empty?

          raise Error, format(SERVICES_MESSAGE, count: services.size, names: services.map(&:name).join(", "))
        end

        def servable?(project)
          Boto::Templates.http?(project.template) || Boto::Templates.frontend?(project.template)
        end

        # A frontend has no Boto boot: its dist/ is served as it is, by the same server and workers as a service.
        def serve_frontend(project, options)
          shutdown = shutdown_options(options)
          server = server_factory.call(frontend_apps(project), host: DEPLOY_HOST)
          count = ProcessCount.resolve(option: processes(options), env: env, reloading: false,
                                       default: DEFAULT_PROCESSES)
          return serve_frontend_processes(server, count, shutdown) if count > ProcessCount::SINGLE

          run_until_shutdown(server, shutdown, Boto::CLI::ShutdownSignal.new)
        rescue Interrupt
          out.puts Run::STOP_MESSAGE
          SUCCESS
        end

        # The same checks `boto run` makes, which a frontend does not go through.
        def shutdown_options(options)
          timeout = options.fetch(:shutdown_timeout, Run::DEFAULT_SHUTDOWN_TIMEOUT)
          drain = options.fetch(:drain_delay, Run::DEFAULT_DRAIN_DELAY)
          raise Error, %(invalid shutdown timeout "#{timeout}") unless timeout.positive?
          raise Error, %(invalid drain delay "#{drain}") if drain.negative?

          { shutdown_timeout: timeout, drain_delay: drain }
        end

        # Raises when dist/ is missing, before anything listens.
        def frontend_apps(project)
          site = StaticSite.new(File.join(cwd, project.path, DIST_DIR), base: SITE_BASE)
          { frontend_port(project) => site }
        end

        def frontend_port(project)
          entry = PortPlan::Entry.new(name: project.name, refs: [], gateway: false,
                                      declared_port: declared_port(project))
          plan = PortPlan.new(entries: [entry], base_port: Run::DEFAULT_PORT, host: DEPLOY_HOST,
                              free_port: Run::DEFAULT_FREE_PORT)
          plan.call.ports.fetch(project.name)
        end

        # The process PORT beats the project's own .env, as it does for a lone service in `boto run`.
        def declared_port(project)
          env[Run::PORT_VARIABLE] || project_env(project)[Run::PORT_VARIABLE]
        end

        def project_env(project)
          Boto::Env::Files.read(File.join(cwd, project.path), env_name: deploy_env.fetch(Run::ENV_VARIABLE))
        end

        def serve_frontend_processes(server, count, shutdown)
          server.bind
          pool = worker_pool_factory.call(count: count, timeout: worker_timeout(shutdown), err: err)
          pool.run do
            # Only TERM reaches the worker, as in `boto run`: a terminal Ctrl-C would otherwise count twice.
            trap("INT", "IGNORE")
            run_until_shutdown(server, shutdown, Boto::CLI::ShutdownSignal.new(signals: %w[TERM]))
          end
        end

        def run_until_shutdown(server, shutdown, signals)
          signals.install { server.run { drain_on_signal(server, signals, shutdown) } }
          signals.repeated? ? FAILURE : SUCCESS
        end

        def drain_on_signal(server, signals, shutdown)
          signals.wait
          out.puts format(Run::DRAIN_MESSAGE, shutdown[:shutdown_timeout])
          server.drain(delay: shutdown[:drain_delay], timeout: shutdown[:shutdown_timeout],
                       interrupted: -> { signals.repeated? })
        end

        def worker_timeout(shutdown)
          shutdown[:shutdown_timeout] + shutdown[:drain_delay] + Run::EXIT_MARGIN
        end

        # The same arguments `boto run` gets, with the production choices fixed: no reload, listen on all interfaces.
        def run_argv(name, options)
          [name, "--host", DEPLOY_HOST, "--no-reload",
           "--shutdown-timeout", options.fetch(:shutdown_timeout, Run::DEFAULT_SHUTDOWN_TIMEOUT).to_s,
           "--drain-delay", options.fetch(:drain_delay, Run::DEFAULT_DRAIN_DELAY).to_s,
           "--processes", processes(options)]
        end

        # Production uses every core unless --processes or BOTO_PROCESSES says otherwise.
        def processes(options)
          options.fetch(:processes) { env.fetch(ProcessCount::ENV_VARIABLE, DEFAULT_PROCESSES) }
        end

        def deploy_env
          return env if env.key?(Run::ENV_VARIABLE)

          env.to_h.merge(Run::ENV_VARIABLE => PRODUCTION_ENV)
        end
      end
    end
  end
end
