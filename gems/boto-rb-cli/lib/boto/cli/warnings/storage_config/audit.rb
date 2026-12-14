# frozen_string_literal: true

require "open3"

module Boto
  module CLI
    module Warnings
      module StorageConfig
        # The storage checks of `boto check` for the selected projects: failures fail the check, warnings only print.
        # `configuration` is a lambda (name, env_name) that returns the project's Configuration, or nil when it fails.
        class Audit
          ENVIRONMENTS_FOLDER = File.join("config", "environments")
          USUAL_ENVIRONMENTS = %w[development test production].freeze

          def initialize(projects:, root:, env:, gems:, configuration:, runner: Open3.method(:capture2e))
            @projects = projects
            @root = root
            @env = env
            @gems = gems
            @configuration = configuration
            @runner = runner
          end

          def failures = reports.flat_map(&:failures)

          def warnings = reports.flat_map(&:warnings)

          private

          def reports = @reports ||= @projects.map { report(_1) }

          def report(project)
            Report.new(project: project, root: @root, env: @env, runner: @runner,
                       configurations: configurations(project), allowed_gems: @gems.storage_gems(project.name))
          end

          # Only an HTTP project boots, so only it has app.storage to read in each environment.
          def configurations(project)
            return {} unless Boto::Templates.http?(project.template)

            environments(project).to_h { [_1, @configuration.call(project.name, _1)] }.compact
          end

          def environments(project)
            folders = Dir.glob("*/", base: File.join(@root, project.path, ENVIRONMENTS_FOLDER))
            (USUAL_ENVIRONMENTS + folders.map { File.basename(_1) }).uniq
          end
        end
      end
    end
  end
end
