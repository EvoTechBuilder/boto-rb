# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      module StorageConfig
        # config/storage.yml declares services that no environment picks with app.storage. Only warns.
        class AppStorageMissing
          MESSAGE = "%<name>s: %<path>s declares services but no app.storage picks one " \
                    "(set it in config/app.rb or config/environments/<env>/app.rb)"

          def initialize(project:, services:, configurations:)
            @project = project
            @services = services
            @configurations = configurations
          end

          def warnings
            return [] if @configurations.empty? || @configurations.each_value.any?(&:storage)

            [format(MESSAGE, name: @project.name, path: @services.path)]
          end
        end
      end
    end
  end
end
