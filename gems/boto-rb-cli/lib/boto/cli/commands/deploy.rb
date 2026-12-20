# frozen_string_literal: true

module Boto
  module CLI
    module Commands
      class Deploy < Command
        SUMMARY = "Prepare and run a service for production"
        USAGE = "Usage: boto deploy [--shutdown-timeout N] [--drain-delay N]\n       " \
                "boto deploy prepare <project> --out DIR"
        POSITION = 14
        PREPARE = "prepare"
        DEPLOY_HOST = "0.0.0.0"
        PRODUCTION_ENV = "production"
        SERVICE_OPTION_KEYS = %i[shutdown_timeout drain_delay processes io_timeout].freeze
        DEFAULT_PROCESSES = "auto"
        OPTIONS = [
          Option.new(key: :out, flags: %w[--out], argument: "DIR",
                     description: "Directory of the reduced solution, outside the solution (prepare)"),
          *Run::OPTIONS.select { |option| SERVICE_OPTION_KEYS.include?(option.key) }
        ].freeze
        MANAGEMENT_UI = Boto::Botofile::MANAGEMENT_UI_PROJECT
        MANAGEMENT_UI_MISSING_MESSAGE = "the management UI needs the boto-rb-management-ui gem in the bundle"
        NO_SERVICE_MESSAGE = "no service to deploy in this solution: build it with `boto deploy prepare <project>`"
        SERVICES_MESSAGE = "this solution has %<count>d services (%<names>s); " \
                           "build the image with `boto deploy prepare <project>`"
        SECRET_KEY_VARIABLE = "BOTO_SECRET_KEY"
        SECRET_KEY_MESSAGE = "project %<name>s is a web project and needs BOTO_SECRET_KEY in the environment " \
                             "or secret_key in its credentials (outside development): " \
                             "generate one with: ruby -rsecurerandom -e 'puts SecureRandom.hex(32)'"
        DIST_DIR = "dist"
        SITE_BASE = "/"

        def initialize(argv, out:, err:, cwd:, process_runner: Deployment::Preparation::DEFAULT_PROCESS_RUNNER,
                       server_factory: Run::DEFAULT_SERVER_FACTORY,
                       worker_pool_factory: Run::DEFAULT_WORKER_POOL_FACTORY, env: ENV, invoked_from: nil)
          super(argv, out: out, err: err, cwd: cwd, env: env, invoked_from: invoked_from)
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
          Deployment::Preparation.new(args, out: out, err: err, cwd: cwd, invoked_from: invoked_from,
                                            process_runner: process_runner, load_solution: -> { solution },
                                            default_project: default_project).call
        end

        def serve(args)
          out.sync = true if out.respond_to?(:sync=) # the production logs reach the container's stdout as they happen
          options = parse_serve(args)
          return serve_management_ui(solution, options) if management_ui?

          project = service_project(solution)
          return serve_frontend(project, options) if static_frontend?(project)

          require_secret_key(project)
          Run.new(run_argv(project.name, options), out: out, err: err, cwd: cwd,
                                                   server_factory: server_factory,
                                                   worker_pool_factory: worker_pool_factory, env: deploy_env).call
        end

        # The image carries no .env files, so the key comes from the environment or the credentials; without either the
        # boot would fail later and vaguer. With credentials, the boot reports a missing secret_key itself.
        def require_secret_key(project)
          return unless Boto::Templates.web?(project.template)
          return if deploy_env[Run::ENV_VARIABLE] == Run::DEFAULT_ENV
          return unless env[SECRET_KEY_VARIABLE].to_s.empty?
          return if File.file?(File.join(cwd, project.path, Boto::Credentials::Store::RELATIVE_PATH))

          raise Error, format(SECRET_KEY_MESSAGE, name: project.name)
        end

        def parse_serve(args)
          values = {}
          positional = option_parser(values).parse(args)
          raise Error, USAGE unless positional.empty? && !values.key?(:out)

          values
        rescue OptionParser::ParseError => e
          raise Error, e.message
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
          service = service_loop(frontend_apps(project), options)
          count = process_count(options)
          return service.run_workers(count: count) if count > Server::ProcessCount::SINGLE

          service.run
        rescue Interrupt
          out.puts Run::STOP_MESSAGE
          SUCCESS
        end

        # The management UI has no project: it takes PORT (or a free port) and listens on all interfaces, like a
        # service. In workers, run_workers starts it in each one; the single process starts and stops it here.
        def serve_management_ui(plan, options)
          app = management_ui_app(plan)
          service = service_loop({ port_for(MANAGEMENT_UI, env[Run::PORT_VARIABLE]) => app }, options)
          count = process_count(options)
          return service.run_workers(count: count, apps: [app]) if count > Server::ProcessCount::SINGLE

          run_started(app) { service.run }
        rescue Interrupt
          out.puts Run::STOP_MESSAGE
          SUCCESS
        end

        def management_ui? = default_project == MANAGEMENT_UI

        def management_ui_app(plan)
          require_management_ui
          context = Companion::Context.new(solution: plan, apps: {}, frontends: {}, ports: {}, gateways: [],
                                           env_name: PRODUCTION_ENV, host: DEPLOY_HOST)
          setup = Boto::ManagementUi::Setup.new(env_name: PRODUCTION_ENV, env: env)
          Boto::ManagementUi::App.new(context, setup: setup)
        end

        def require_management_ui
          require "boto/management_ui"
        rescue LoadError
          raise Error, MANAGEMENT_UI_MISSING_MESSAGE
        end

        def run_started(app)
          app.start
          yield
        ensure
          app.stop
        end

        def process_count(options)
          Server::ProcessCount.resolve(option: processes(options), env: env, reloading: false,
                                       default: DEFAULT_PROCESSES)
        end

        # The shutdown checks `boto run` makes, which the deployed apps do not go through otherwise.
        def service_loop(apps_by_port, options)
          shutdown = { shutdown_timeout: options.fetch(:shutdown_timeout, Run::DEFAULT_SHUTDOWN_TIMEOUT),
                       drain_delay: options.fetch(:drain_delay, Run::DEFAULT_DRAIN_DELAY) }
          Server::ServiceLoop.check_shutdown!(**shutdown)
          server = server_factory.call(apps_by_port, host: DEPLOY_HOST, io_timeout: io_timeout(options))
          Server::ServiceLoop.new(server: server, out: out, err: err,
                                  worker_pool_factory: worker_pool_factory, **shutdown)
        end

        # Raises when dist/ is missing, before anything listens.
        def frontend_apps(project)
          site = Boto::StaticSite.new(File.join(cwd, project.path, DIST_DIR), base: SITE_BASE)
          { frontend_port(project) => site }
        rescue Boto::App::BootError => e
          raise Error, e.message
        end

        def frontend_port(project)
          port_for(project.name, declared_port(project))
        end

        def port_for(name, declared)
          entry = Server::PortPlan::Entry.new(name: name, refs: [], gateway: false, declared_port: declared)
          plan = Server::PortPlan.new(entries: [entry], base_port: Run::DEFAULT_PORT, host: DEPLOY_HOST,
                                      free_port: Run::DEFAULT_FREE_PORT)
          plan.call.ports.fetch(name)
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
           "--io-timeout", io_timeout(options).to_s,
           "--processes", processes(options)]
        end

        def io_timeout(options)
          Server.resolve_io_timeout(option: options[:io_timeout], env: env)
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
