# frozen_string_literal: true

module Boto
  module CLI
    module Commands
      class Check < Command
        # Warnings about model fields that the database can leave NULL while the model requires them.
        class ModelWarnings
          # The columns are read from the development database, the one `boto db` migrates by default.
          SCHEMA_ENV_NAME = "development"
          DATABASE_CONFIG = File.join("config", "database.yml")

          def initialize(scope)
            @scope = scope
          end

          def nullable_required
            @scope.http_projects.select { database_config?(it) }.flat_map { nullable_required_warnings(it) }
          end

          private

          def database_config?(project)
            File.file?(File.join(@scope.dir(project), DATABASE_CONFIG))
          end

          # Boots the project in development to reach its repositories and their database. A project that does not boot
          # (no database, no tables yet) gets no warning here: the boot reports it.
          def nullable_required_warnings(project)
            boot = @scope.silent_boot
            boot.app(project.name, env_name: SCHEMA_ENV_NAME)
            Warnings::NullableRequiredField.new(repositories: repository_classes(project),
                                                database: project_database(project)).warnings
          rescue StandardError
            []
          ensure
            boot&.shutdown
          end

          def project_database(project)
            Boto::Database::Connections.for(Object.const_get(project.namespace_name))
          end

          # Repositories of the project's namespace. A class whose constant an earlier boot unloaded is left out.
          def repository_classes(project)
            prefix = "#{project.namespace_name}::"
            Boto::Repository.subclasses.select { current_constant?(it) && it.name.start_with?(prefix) }
          end

          def current_constant?(klass)
            klass.name && Object.const_defined?(klass.name) && Object.const_get(klass.name).equal?(klass)
          end
        end
      end
    end
  end
end
