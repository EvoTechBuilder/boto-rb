# frozen_string_literal: true

require "bundler"

module Boto
  module CLI
    module Commands
      class Bundle < Command
        SUMMARY = "Merge the projects' Gemfiles and run bundle"
        USAGE = "Usage: boto bundle [bundle arguments]"
        POSITION = 13
        BUNDLE_COMMAND = "bundle"
        DEFAULT_BUNDLE_ARGUMENTS = %w[install].freeze
        UPDATED_MESSAGE = "Gemfile.projects updated:"
        UP_TO_DATE_MESSAGE = "Gemfile.projects is up to date"
        CHANGE_INDENT = "  "
        # The child bundle must not inherit RUBYOPT=-rbundler/setup from this process: it would resolve
        # the new Gemfile.projects against the installed gems only, and fail before installing them.
        DEFAULT_PROCESS_RUNNER = lambda do |command, chdir:|
          Bundler.with_original_env { system(*command, chdir: chdir) }
        end

        def initialize(argv, out:, err:, cwd:, invoked_from: nil, process_runner: DEFAULT_PROCESS_RUNNER)
          super(argv, out: out, err: err, cwd: cwd, invoked_from: invoked_from)
          @process_runner = process_runner
        end

        # Arguments go to bundle untouched, so the command never parses them itself.
        def call
          sync_projects_gemfile
          @process_runner.call([BUNDLE_COMMAND, *bundle_arguments], chdir: cwd) ? SUCCESS : FAILURE
        end

        private

        def sync_projects_gemfile
          gemfile = Gemfiles::ProjectsGemfile.new(root: cwd, projects: solution.projects)
          content = gemfile.expected
          return out.puts(UP_TO_DATE_MESSAGE) if content == gemfile.current

          changes = Gemfiles::GemfileChanges.new(gemfile.current, content).lines
          gemfile.write(content)
          report_changes(changes)
        end

        def report_changes(changes)
          out.puts(UPDATED_MESSAGE)
          changes.each { out.puts("#{CHANGE_INDENT}#{_1}") }
        end

        def bundle_arguments = argv.empty? ? DEFAULT_BUNDLE_ARGUMENTS : argv
      end
    end
  end
end
