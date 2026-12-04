# frozen_string_literal: true

require "bundler"
require "fileutils"
require "optparse"

module Boto
  module CLI
    module Deployment
      # Builds the reduced solution of `boto deploy prepare`. The solution comes in through load_solution, so the
      # Botofile is read only after the arguments pass the parser.
      class Preparation
        BUNDLE_INSTALL = %w[bundle install].freeze
        GEMFILE = "Gemfile"
        BUNDLE_GEMFILE_ENV = "BUNDLE_GEMFILE"
        BUNDLE_APP_CONFIG_ENV = "BUNDLE_APP_CONFIG"
        BUNDLE_CONFIG_DIR = ".bundle"
        ALWAYS_WITHOUT = %w[development test].freeze
        OUTSIDE_MESSAGE = "--out must be outside the solution"
        NOT_EMPTY_MESSAGE = "--out DIR is not empty"
        INSTALL_FAILED_MESSAGE = "bundle install failed in"
        LABEL_WIDTH = 8
        # The command runs under `bundle exec`, whose BUNDLE_GEMFILE points at the solution: clear it for the copy.
        DEFAULT_PROCESS_RUNNER = lambda do |command, chdir:, env:|
          Bundler.with_unbundled_env { system(env, *command, chdir: chdir) }
        end
        # Built on the original solution, so the OpenAPI documents come from its refs, not from the copy.
        DEFAULT_CLIENT_SYNC = lambda do |root:, solution:, err:|
          Frontend::ClientSync.new(root: root, solution: solution, err: err)
        end

        def initialize(argv, out:, err:, cwd:, load_solution:, invoked_from: nil,
                       process_runner: DEFAULT_PROCESS_RUNNER, default_project: nil,
                       client_sync_factory: DEFAULT_CLIENT_SYNC)
          @argv = argv
          @out = out
          @err = err
          @cwd = cwd
          @invoked_from = invoked_from || cwd
          @load_solution = load_solution
          @process_runner = process_runner
          @default_project = default_project
          @client_sync_factory = client_sync_factory
        end

        def call
          explicit_name, out_option = parse(argv)
          project_name = resolve_project_name(explicit_name)
          plan = load_solution.call
          project = deployable_project(plan, project_name, explicit: explicit_name) unless management_ui?(project_name)
          out_dir = File.expand_path(out_option, invoked_from)
          check_out(out_dir)
          result = GemBundle.new(root: root, solution: plan, project_name: project_name, out: out_dir).copy
          write_client(plan, project, out_dir) if project && Boto::Templates.frontend?(project.template)
          Gemfiles::BundleConfig.new(without: without_groups(plan, result[:skipped])).write(out_dir)
          return fail_install(out_dir) unless install(out_dir)

          report(project_name, out_dir, result)
          Command::SUCCESS
        end

        private

        attr_reader :argv, :out, :err, :cwd, :invoked_from, :load_solution, :process_runner, :default_project,
                    :client_sync_factory

        # The copy brings the project's src/api/ as it was last committed; the fresh one replaces it whole.
        def write_client(plan, project, out_dir)
          FileUtils.rm_rf(File.join(out_dir, project.path, Frontend::ClientSync::API_DIR))
          client_sync_factory.call(root: root, solution: plan, err: err).write(project.name, dir: out_dir)
        end

        # The argument wins over BOTO_PROJECT (passed in as default_project); neither means usage.
        def resolve_project_name(explicit_name)
          name = explicit_name || default_project
          raise Error, Commands::Deploy::USAGE unless name

          name
        end

        def parse(args)
          values = {}
          positional = prepare_parser(values).parse(args)
          raise Error, Commands::Deploy::USAGE unless positional.size <= 1 && values[:out]

          [positional.first, values[:out]]
        rescue OptionParser::ParseError => error
          raise Error, error.message
        end

        def prepare_parser(values)
          OptionParser.new do |parser|
            parser.banner = Commands::Deploy::USAGE
            parser.on("--out DIR") { values[:out] = _1 }
          end
        end

        def deployable_project(plan, name, explicit:)
          project = named_project(plan, name, explicit: explicit)
          return project if Boto::Templates.http?(project.template) || Boto::Templates.frontend?(project.template)

          raise Error, %(project "#{name}" (#{project.template}) cannot be deployed: ) +
                       "only HTTP and frontend projects run as a service"
        end

        def named_project(plan, name, explicit:)
          plan.project(name)
        rescue KeyError
          raise Error, Command.unknown_project_message(name, explicit: explicit)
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

        # The ruby Docker images set BUNDLE_APP_CONFIG=/usr/local/bundle, which would hide the copy's .bundle/config.
        def install(out_dir)
          env = { BUNDLE_GEMFILE_ENV => File.join(out_dir, GEMFILE),
                  BUNDLE_APP_CONFIG_ENV => File.join(out_dir, BUNDLE_CONFIG_DIR) }
          process_runner.call(BUNDLE_INSTALL, chdir: out_dir, env: env)
        end

        def fail_install(out_dir)
          err.puts "#{INSTALL_FAILED_MESSAGE} #{out_dir}"
          Command::FAILURE
        end

        def management_ui?(name) = name == Boto::Botofile::MANAGEMENT_UI_PROJECT

        # The target comes first, and is left out when it ships no project (the management UI).
        def report(project_name, out_dir, result)
          projects = [project_name, *(result[:projects] - [project_name])] & result[:projects]
          out.puts "Preparing #{project_name} in #{out_dir}"
          out.puts row("projects", projects) if projects.any?
          out.puts row("skipped", result[:skipped]) if result[:skipped].any?
          out.puts "Ready: run `boto deploy` in #{out_dir}"
        end

        def row(label, names) = "  #{label.ljust(LABEL_WIDTH)}  #{names.join(", ")}"

        def root = File.expand_path(cwd)
      end
    end
  end
end
