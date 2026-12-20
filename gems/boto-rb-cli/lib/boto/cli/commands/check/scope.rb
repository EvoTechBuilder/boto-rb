# frozen_string_literal: true

require "stringio"

module Boto
  module CLI
    module Commands
      class Check < Command
        # What one run of `boto check` reads: the solution, the projects it selected and the folder it runs in.
        class Scope
          attr_reader :plan, :root, :env

          def initialize(plan:, names:, root:, env:)
            @plan = plan
            @names = names
            @root = root
            @env = env
          end

          def projects
            plan.projects.select { @names.nil? || @names.include?(it.name) }
          end

          # Frontends have no Ruby code, so the isolation, folder and middleware rules skip them.
          def ruby_projects
            projects.reject { Boto::Templates.frontend?(it.template) }
          end

          def http_projects
            projects.select { Boto::Templates.http?(it.template) }
          end

          def web_projects
            projects.select { Boto::Templates.web?(it.template) }
          end

          # A spa with config/plugins.rb runs plugins too, so it is checked like the HTTP projects.
          def site_apps
            projects.select { Frontend::AppFile.with_app?(it, root:) }
          end

          def dir(project) = File.join(root, project.path)

          def layout(project) = Boto::ProjectLayout.new(project, dir: dir(project))

          # Boot's own warnings (skipped isolation, unloadable folders) go to a silent buffer: check prints its own.
          def silent_boot = Boto::Boot.new(plan, root:, warn_output: StringIO.new)

          def configuration(name, env_name: Gemfiles::GemCheck::PRODUCTION)
            return production_config.configuration(name).config if env_name == Gemfiles::GemCheck::PRODUCTION

            silent_boot.configuration(name, env_name:)
          rescue StandardError
            nil # Gemfiles::GemCheck already reports a config that cannot be evaluated
          end

          # One per run: the production configuration of a project is read once, however many checks ask for it.
          def production_config
            @production_config ||= Workspace::ProductionConfig.new(plan, root:, env:)
          end
        end
      end
    end
  end
end
