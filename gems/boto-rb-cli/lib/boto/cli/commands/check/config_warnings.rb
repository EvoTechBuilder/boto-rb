# frozen_string_literal: true

module Boto
  module CLI
    module Commands
      class Check < Command
        # Warnings about the solution's time zone, the credentials key and the values that fall back to the environment.
        class ConfigWarnings
          CONFIG_FOLDER = "config"

          def initialize(scope)
            @scope = scope
          end

          # The DST warning is about the solution, so it prints once; the LocalTime one checks each selected project.
          def time_zone
            plan = @scope.plan
            dst = Warnings::TimeZoneDst.new(time_zone: plan.time_zone, database_time_zone: plan.database_time_zone)
            dst.warnings + @scope.projects.flat_map { local_time_warnings(it) }
          end

          def credentials_key
            @scope.projects.flat_map { credentials_key_warnings(it) }
          end

          def env_fallback
            @scope.ruby_projects.flat_map { env_fallback_warnings(it) }
          end

          private

          def local_time_warnings(project)
            Warnings::LocalTimeWithoutZone.new(project: project, dir: @scope.dir(project),
                                               time_zone: @scope.plan.time_zone).warnings
          end

          def credentials_key_warnings(project)
            Warnings::CredentialsKey.new(project: project, root: @scope.root, env: @scope.env).warnings
          end

          # A project whose configuration does not evaluate is reported by GemCheck, so it has no warning here.
          def env_fallback_warnings(project)
            keys = @scope.production_config.configuration(project.name).fallback_keys
            Warnings::EnvFallback.new(path: File.join(project.path, CONFIG_FOLDER), keys:).warnings
          rescue StandardError
            []
          end
        end
      end
    end
  end
end
