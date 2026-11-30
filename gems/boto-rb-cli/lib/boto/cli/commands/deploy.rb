# frozen_string_literal: true

require "bundler"

module Boto
  module CLI
    module Commands
      class Deploy < Command
        SUMMARY = "Prepare and run a service for production"
        USAGE = "Usage: boto deploy prepare <project> --out DIR"
        POSITION = 14
        PREPARE = "prepare"
        OPTIONS = [
          Option.new(key: :out, flags: %w[--out], argument: "DIR",
                     description: "Directory of the reduced solution, outside the solution")
        ].freeze
        BUNDLE_INSTALL = %w[bundle install].freeze
        GEMFILE = "Gemfile"
        BUNDLE_GEMFILE_ENV = "BUNDLE_GEMFILE"
        ALWAYS_WITHOUT = %w[development test].freeze
        OUTSIDE_MESSAGE = "--out must be outside the solution"
        NOT_EMPTY_MESSAGE = "--out DIR is not empty"
        INSTALL_FAILED_MESSAGE = "bundle install failed in"
        LABEL_WIDTH = 8
        # The command runs under `bundle exec`, whose BUNDLE_GEMFILE points at the solution: clear it for the copy.
        DEFAULT_PROCESS_RUNNER = lambda do |command, chdir:, env:|
          Bundler.with_unbundled_env { system(env, *command, chdir: chdir) }
        end

        def initialize(argv, out:, err:, cwd:, process_runner: DEFAULT_PROCESS_RUNNER)
          super(argv, out: out, err: err, cwd: cwd)
          @process_runner = process_runner
        end

        def call
          subcommand, *rest = argv
          raise Error, USAGE unless subcommand == PREPARE

          prepare(rest)
        end

        private

        def prepare(args)
          project_name, out_option = parse_prepare(args)
          plan = solution
          project = deployable_project(plan, project_name)
          out_dir = File.expand_path(out_option, root)
          check_out(out_dir)
          result = DeployBundle.new(root: root, solution: plan, project_name: project.name, out: out_dir).copy
          BundleConfig.new(without: without_groups(plan, result[:skipped])).write(out_dir)
          return fail_install(out_dir) unless install(out_dir)

          report(project.name, out_dir, result)
          SUCCESS
        end

        def parse_prepare(args)
          values = {}
          positional = option_parser(values).parse(args)
          raise Error, USAGE unless positional.size == 1 && values[:out]

          [positional.first, values[:out]]
        rescue OptionParser::ParseError => error
          raise Error, error.message
        end

        def deployable_project(plan, name)
          project = named_project(plan, name)
          return project if Boto::Templates.http?(project.template)

          raise Error, %(project "#{name}" (#{project.template}) cannot be deployed: ) +
                       "only HTTP projects run as a service"
        end

        def named_project(plan, name)
          plan.project(name)
        rescue KeyError
          raise Error, %(unknown project "#{name}")
        end

        def check_out(dir)
          raise Error, OUTSIDE_MESSAGE if inside_solution?(dir)
          raise Error, NOT_EMPTY_MESSAGE if File.exist?(dir) && !empty_directory?(dir)
        end

        def inside_solution?(dir) = dir == root || dir.start_with?(root + File::SEPARATOR)

        def empty_directory?(dir) = File.directory?(dir) && Dir.empty?(dir)

        def without_groups(plan, skipped)
          [*ALWAYS_WITHOUT, *skipped.map { plan.project(_1).bundle_group.to_s }]
        end

        def install(out_dir)
          env = { BUNDLE_GEMFILE_ENV => File.join(out_dir, GEMFILE) }
          @process_runner.call(BUNDLE_INSTALL, chdir: out_dir, env: env)
        end

        def fail_install(out_dir)
          err.puts "#{INSTALL_FAILED_MESSAGE} #{out_dir}"
          FAILURE
        end

        def report(project_name, out_dir, result)
          projects = [project_name, *(result[:projects] - [project_name])]
          out.puts "Preparing #{project_name} in #{out_dir}"
          out.puts row("projects", projects)
          out.puts row("skipped", result[:skipped]) if result[:skipped].any?
          out.puts "Ready: run `boto deploy` in #{out_dir}"
        end

        def row(label, names) = "  #{label.ljust(LABEL_WIDTH)}  #{names.join(", ")}"

        def root = File.expand_path(cwd)
      end
    end
  end
end
