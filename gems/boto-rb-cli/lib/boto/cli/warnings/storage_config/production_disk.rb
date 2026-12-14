# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      module StorageConfig
        # Production that stores files on a Disk or a Memory: the files stay with one container, or go with it.
        # Only warns.
        class ProductionDisk
          DISK_MESSAGE = "%<name>s: production uses the Disk service %<storage>s: its files stay in one container " \
                         "unless its root is a volume mounted on the server (S3 or R2 work from any container)"
          MEMORY_MESSAGE = "%<name>s: production uses the Memory service %<storage>s: its files are lost on restart"
          MESSAGES = {
            StorageServices::DISK => DISK_MESSAGE,
            StorageServices::MEMORY => MEMORY_MESSAGE
          }.freeze

          def initialize(project:, services:, configurations:)
            @project = project
            @services = services
            @configurations = configurations
          end

          def warnings
            storage = @configurations[Gemfiles::GemCheck::PRODUCTION]&.storage&.to_s
            message = MESSAGES[@services.data.dig(storage, StorageServices::SERVICE_KEY)]
            message ? [format(message, name: @project.name, storage: storage)] : []
          end
        end
      end
    end
  end
end
