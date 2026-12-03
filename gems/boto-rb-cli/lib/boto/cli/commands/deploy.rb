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

        def initialize(argv, out:, err:, cwd:, process_runner: Deployment::Preparation::DEFAULT_PROCESS_RUNNER,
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
          Deployment::Preparation.new(args, out: out, err: err, cwd: cwd, process_runner: process_runner,
                                      load_solution: -> { solution }, default_project: default_project).call
        end

        def serve(args)
          out.sync = true if out.respond_to?(:sync=) # the production logs reach the container's stdout as they happen
          options = parse_serve(args)
          project = service_project(solution)
          return serve_frontend(project, options) if static_frontend?(project)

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

        # A spa with config/plugins.rb runs through Run like an HTTP service; the spa of 0040 has no Boto boot.
        def static_frontend?(project)
          Boto::Templates.frontend?(project.template) && !Frontend::AppFile.with_app?(project, root: cwd)
        end

        # The dist/ is served as it is, by the same server and workers as a service.
        def serve_frontend(project, options)
          service = frontend_loop(project, options)
          count = Server::ProcessCount.resolve(option: processes(options), env: env, reloading: false,
                                       default: DEFAULT_PROCESSES)
          return service.run_workers(count: count) if count > Server::ProcessCount::SINGLE

          service.run
        rescue Interrupt
          out.puts Run::STOP_MESSAGE
          SUCCESS
        end

        # The shutdown checks `boto run` makes, which a frontend does not go through; dist/ is checked before binding.
        def frontend_loop(project, options)
          shutdown = { shutdown_timeout: options.fetch(:shutdown_timeout, Run::DEFAULT_SHUTDOWN_TIMEOUT),
                       drain_delay: options.fetch(:drain_delay, Run::DEFAULT_DRAIN_DELAY) }
          Server::ServiceLoop.check_shutdown!(**shutdown)
          server = server_factory.call(frontend_apps(project), host: DEPLOY_HOST)
          Server::ServiceLoop.new(server: server, out: out, err: err,
                                  worker_pool_factory: worker_pool_factory, **shutdown)
        end

        # Raises when dist/ is missing, before anything listens.
        def frontend_apps(project)
          site = Boto::StaticSite.new(File.join(cwd, project.path, DIST_DIR), base: SITE_BASE)
          { frontend_port(project) => site }
        rescue Boto::App::BootError => error
          raise Error, error.message
        end

        def frontend_port(project)
          entry = Server::PortPlan::Entry.new(name: project.name, refs: [], gateway: false,
                                      declared_port: declared_port(project))
          plan = Server::PortPlan.new(entries: [entry], base_port: Run::DEFAULT_PORT, host: DEPLOY_HOST,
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

        # The same arguments `boto run` gets, with the production choices fixed: no reload, listen on all interfaces.
        def run_argv(name, options)
          [name, "--host", DEPLOY_HOST, "--no-reload",
           "--shutdown-timeout", options.fetch(:shutdown_timeout, Run::DEFAULT_SHUTDOWN_TIMEOUT).to_s,
           "--drain-delay", options.fetch(:drain_delay, Run::DEFAULT_DRAIN_DELAY).to_s,
           "--processes", processes(options)]
        end

        # Production uses every core unless --processes or BOTO_PROCESSES says otherwise.
        def processes(options)
          options.fetch(:processes) { env.fetch(Server::ProcessCount::ENV_VARIABLE, DEFAULT_PROCESSES) }
        end

        def deploy_env
          return env if env.key?(Run::ENV_VARIABLE)

          env.to_h.merge(Run::ENV_VARIABLE => PRODUCTION_ENV)
        end
      end
    end
  end
end
