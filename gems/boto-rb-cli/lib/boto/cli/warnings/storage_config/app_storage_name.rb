# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      module StorageConfig
        # `app.storage :name` must name a service of config/storage.yml, in any environment (a missing file counts).
        # Failure: `boto check` exits 1. `configurations` maps each environment name to its Configuration.
        class AppStorageName
          MESSAGE = "%<name>s: app.storage :%<storage>s (%<envs>s) names no service in %<path>s"

          def initialize(project:, services:, configurations:)
            @project = project
            @services = services
            @configurations = configurations
          end

          def failures
            storage_names.reject { @services.names.include?(it) }.map { message(it) }
          end

          private

          # app.storage gives a Symbol; the file's names are Strings.
          def storage_names = @configurations.each_value.filter_map { it.storage&.to_s }.uniq

          def message(storage)
            envs = @configurations.select { |_env, config| config.storage&.to_s == storage }.keys
            format(MESSAGE, name: @project.name, storage: storage, envs: envs.join(", "), path: @services.path)
          end
        end
      end
    end
  end
end
