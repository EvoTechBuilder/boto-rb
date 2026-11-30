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
        SERVICES_MESSAGE = "this solution has %<count>d HTTP projects (%<names>s); " \
                           "build the image with `boto deploy prepare <project>`"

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
          services = plan.projects.select { |project| Boto::Templates.http?(project.template) }
          return services.first if services.one?
          raise Error, NO_SERVICE_MESSAGE if services.empty?

          raise Error, format(SERVICES_MESSAGE, count: services.size, names: services.map(&:name).join(", "))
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
