# frozen_string_literal: true

module Boto
  module CLI
    module Commands
      class Check < Command
        SUMMARY = "Check that projects only use the projects they reference"
        USAGE = "Usage: boto check [project]"
        POSITION = 6

        def call
          plan = solution
          names = requested_names(plan)
          warn_blocking_gems
          problems = problems(plan, names)
          return report_problems(problems) if problems.any?

          count = (names || plan.projects).size
          out.puts "No isolation violations in #{count} #{count == 1 ? "project" : "projects"}"
          SUCCESS
        end

        private

        def problems(plan, names)
          gems = GemCheck.new(plan, root: cwd)
          checked = names || plan.projects.map(&:name)
          isolation_problems(plan, names) + gems.gemfile_problems + gems.plugin_problems(checked)
        end

        def isolation_problems(plan, names)
          violations = Boto::Isolation.check(plan, root: cwd, projects: names)
          violations.any? ? [Boto::IsolationError.new(violations).message] : []
        end

        def requested_names(plan)
          raise Error, USAGE if argv.size > 1

          explicit = argv.first
          name = explicit || default_project
          return unless name

          verify_project(plan, name, explicit: explicit)
          [name]
        end

        def verify_project(plan, name, explicit:)
          plan.project(name)
        rescue KeyError
          raise Error, self.class.unknown_project_message(name, explicit: explicit)
        end

        def warn_blocking_gems
          BlockingGems.new(root: cwd).warnings.each { err.puts _1 }
        end

        def report_problems(problems)
          err.puts problems.join("\n\n")
          FAILURE
        end
      end
    end
  end
end
