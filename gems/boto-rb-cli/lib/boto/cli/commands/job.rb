# frozen_string_literal: true

require "optparse"

module Boto
  module CLI
    module Commands
      # Inspects and runs the jobs of a project's queue, through the console of its :jobs plugin. The project boots like
      # `boto console` does: its jobs loop is never started here.
      class Job < Command
        SUMMARY = "List, inspect, retry, run or prune the background jobs of a project"
        USAGE = "Usage: boto job <list|status|retry|run|prune> [project] [args] [options]"
        POSITION = 18
        SUBCOMMANDS = %w[list status retry run prune].freeze
        NO_PLUGIN_MESSAGE = %(project "%s" has no :jobs (add plugin.use :jobs to its config/plugins.rb))
        NO_PROJECT_MESSAGE = "no project: name one, run from its folder, or set BOTO_PROJECT"
        DATABASE_MESSAGE = "database error: %s"
        REFUSED = "Boto::Jobs::Console::Refused"
        DATABASE_ERROR = "Boto::Orm::Error"
        OPTIONS = [
          Option.new(key: :status, flags: %w[--status], argument: "S", description: "list: only jobs with this status"),
          Option.new(key: :job, flags: %w[--job], argument: "NAME", description: "list: only jobs of this class"),
          Option.new(key: :limit, flags: %w[--limit], argument: "N", type: Integer,
                     description: "list: how many jobs, newest first (default #{Jobs::Arguments::DEFAULT_LIMIT})"),
          Option.new(key: :again, flags: %w[--again], description: "run: run a batch again even if it completed"),
          Option.new(key: :older_than, flags: %w[--older-than], argument: "AGE",
                     description: "prune: completed batches older than this, like 90d or 12h")
        ].freeze
        DEFAULT_BOOT = ->(plan, root:, env:) { Boto::Boot.new(plan, root:, env:) }
        PANEL = "BOTO_DEVELOPMENT_PANEL"
        MANAGEMENT_PORT = "BOTO_MANAGEMENT_PORT"
        DEFAULT_MANAGEMENT_PORT = "3900"
        LOOPBACK_URL = "http://127.0.0.1"

        def initialize(argv, out:, err:, cwd:, env: ENV, invoked_from: nil, boot: DEFAULT_BOOT, interrupts: nil)
          super(argv, out: out, err: err, cwd: cwd, env: env, invoked_from: invoked_from)
          @boot = boot
          @interrupts = interrupts
        end

        def call
          options = {}
          subcommand, *words = parse_arguments(options)
          raise Error, USAGE unless SUBCOMMANDS.include?(subcommand)

          args = Jobs::Arguments.new(subcommand, words, options, usage: USAGE).parse
          name = args.project || default_project
          raise Error, NO_PROJECT_MESSAGE if name.nil?

          with_console(name, explicit: args.project, env: boot_env(subcommand)) do |console|
            perform(subcommand, console, args)
          end
        end

        private

        def parse_arguments(options)
          option_parser(options).parse(argv)
        rescue OptionParser::ParseError => e
          raise Error, e.message
        end

        def perform(subcommand, console, args)
          case subcommand
          when "list" then list(console, args)
          when "status" then show(console, args)
          when "retry" then requeue(console, args)
          when "run" then run_job(console, args)
          when "prune" then prune(console, args)
          end
        rescue StandardError => e
          raise Error, e.message if refused?(e)
          raise Error, format(DATABASE_MESSAGE, e.class.name) if database_error?(e)

          raise
        end

        # By name: the gem is loaded only in a project with :jobs, so the rescue never names its constants.
        def refused?(error) = error.class.ancestors.any? { it.name == REFUSED }

        def database_error?(error) = error.class.ancestors.any? { it.name == DATABASE_ERROR }

        def show(console, args)
          formatter.detail(console.detail(args.id))
          SUCCESS
        end

        def requeue(console, args)
          console.requeue(args.id)
          formatter.requeued(args.id)
          SUCCESS
        end

        def list(console, args)
          formatter.list(console.jobs(status: args.status, job: args.job_filter, limit: args.limit))
          SUCCESS
        end

        # The signal is asked between steps: a batch ends its chunk, another job is stopped and released.
        def run_job(console, args)
          interrupts = @interrupts || Jobs::Interrupts.new
          result = interrupts.around do
            console.run(args.job, params: args.params, again: args.again, interrupt: interrupts.method(:requested))
          end
          formatter.run(result)
        end

        def prune(console, args)
          formatter.pruned(console.prune(older_than: args.older_than))
          SUCCESS
        end

        def formatter = @formatter ||= Jobs::Formatter.new(out)

        def option_parser(values)
          OptionParser.new do |parser|
            parser.banner = USAGE
            self.class.options.each { |option| add_option(parser, option, values) }
          end
        end

        # `run` is a process of its own: in development its counts reach the panel of `boto run` over HTTP on this
        # machine. Only `run` gets the address, so the other subcommands send nothing.
        def boot_env(subcommand)
          return env unless subcommand == "run"

          port = env[MANAGEMENT_PORT].to_s
          env.to_h.merge(PANEL => "#{LOOPBACK_URL}:#{port.empty? ? DEFAULT_MANAGEMENT_PORT : port}")
        end

        def with_console(name, explicit:, env:)
          plan = solution
          verify_project(plan, name, explicit:)
          boot = @boot.call(plan, root: cwd, env:)
          app = boot.app(name, env_name: env_name)
          plugin = Server::BackgroundJobs.plugin_of(app) or raise Error, format(NO_PLUGIN_MESSAGE, name)
          console = plugin.console
          console.prepare
          yield console
        ensure
          boot&.shutdown
        end

        def verify_project(plan, name, explicit:)
          plan.project(name)
        rescue KeyError
          raise Error, self.class.unknown_project_message(name, explicit:)
        end

        def env_name = env.fetch(Run::ENV_VARIABLE, Run::DEFAULT_ENV)
      end
    end
  end
end
