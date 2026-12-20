# frozen_string_literal: true

module Boto
  module CLI
    module Commands
      class Check < Command
        # Warnings about a project's folders, lockfile, database and the libraries it uses.
        class ProjectWarnings
          def initialize(scope)
            @scope = scope
          end

          def loaded_folders
            @scope.ruby_projects.flat_map { Warnings::LoadedFolders.new(project: it, layout: @scope.layout(it)).warnings }
          end

          def database_outside_http
            @scope.projects.flat_map { Warnings::DatabaseOutsideHttp.new(project: it, dir: @scope.dir(it)).warnings }
          end

          def project_lockfile
            @scope.projects.flat_map { Warnings::ProjectLockfile.new(project: it, dir: @scope.dir(it)).warnings }
          end

          def sequel_usage
            @scope.ruby_projects.flat_map { Warnings::SequelUsage.new(project: it, dir: @scope.dir(it)).warnings }
          end

          def mysql_database
            @scope.projects.flat_map { Warnings::MysqlDatabase.new(project: it, dir: @scope.dir(it)).warnings }
          end
        end
      end
    end
  end
end
