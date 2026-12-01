# frozen_string_literal: true

require "stringio"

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
          warn_legacy_plugin_config(plan, names)
          warn_monitor_url(plan, names)
          warn_loaded_folders(plan, names)
          warn_middleware_names(plan, names)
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

        def warn_legacy_plugin_config(plan, names)
          http_projects(plan, names).flat_map { legacy_plugin_warnings(plan, _1) }.each { err.puts _1 }
        end

        def warn_monitor_url(plan, names)
          http_projects(plan, names).flat_map { monitor_url_warnings(plan, _1) }.each { err.puts _1 }
        end

        def warn_loaded_folders(plan, names)
          plan.projects.select { names.nil? || names.include?(_1.name) }
              .flat_map { loaded_folder_warnings(_1) }
              .each { err.puts _1 }
        end

        def warn_middleware_names(plan, names)
          plan.projects.select { names.nil? || names.include?(_1.name) }
              .flat_map { middleware_name_warnings(_1) }
              .each { err.puts _1 }
        end

        def loaded_folder_warnings(project)
          LoadedFoldersNotice.new(project: project, layout: project_layout(project)).warnings
        end

        def middleware_name_warnings(project)
          MiddlewareNameNotice.new(project: project, layout: project_layout(project)).warnings
        end

        def project_layout(project)
          Boto::ProjectLayout.new(project, dir: File.join(cwd, project.path))
        end

        def monitor_url_warnings(plan, project)
          MonitorUrlWarning.new(project: project.name, configuration: configuration_for(plan, project.name)).warnings
        end

        def http_projects(plan, names)
          plan.projects.select do |project|
            Boto::Templates.http?(project.template) && (names.nil? || names.include?(project.name))
          end
        end

        def legacy_plugin_warnings(plan, project)
          LegacyPluginConfig.new(project: project.name, dir: File.join(cwd, project.path),
                                 configuration: configuration_for(plan, project.name)).warnings
        end

        # Boot's own warnings go to a silent buffer: LegacyPluginConfig gives the messages here instead.
        def configuration_for(plan, name)
          boot = Boto::Boot.new(plan, root: cwd, warn_output: StringIO.new)
          boot.configuration(name, env_name: GemCheck::PRODUCTION)
        rescue StandardError
          nil # GemCheck already reports a config that cannot be evaluated
        end

        def report_problems(problems)
          err.puts problems.join("\n\n")
          FAILURE
        end
      end
    end
  end
end
