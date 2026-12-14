# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      module StorageConfig
        # The storage problems of one project. A failure stops the rest: its checks would read a broken file.
        # `configurations` maps each environment name to its Configuration (empty for a project that does not boot).
        class Report
          def initialize(project:, root:, env:, configurations:, allowed_gems:, runner:)
            @project = project
            @root = root
            @dir = File.join(root, project.path)
            @services = StorageServices.new(project: project, root: root, env: env)
            @configurations = configurations
            @allowed_gems = allowed_gems
            @runner = runner
          end

          def failures
            return placement.failures if placement.failures.any?
            return @services.failures if @services.failures.any?

            undeclared_failures + app_storage_failures
          end

          def warnings
            return [] if placement.failures.any? || @services.failures.any?
            return attachment_warnings unless @services.present?

            present_warnings
          end

          private

          def placement = @placement ||= Placement.new(project: @project, services: @services)

          def undeclared_failures
            UndeclaredService.new(project: @project, services: @services, allowed_gems: @allowed_gems).failures
          end

          def app_storage_failures
            AppStorageName.new(project: @project, services: @services, configurations: @configurations).failures
          end

          def attachment_warnings
            AttachmentWithoutStorage.new(project: @project, dir: @dir).warnings
          end

          def present_warnings
            [AppStorageMissing.new(project: @project, services: @services, configurations: @configurations),
             ProductionDisk.new(project: @project, services: @services, configurations: @configurations),
             RootIgnored.new(project: @project, root: @root, services: @services, runner: @runner),
             LiteralKeys.new(services: @services)].flat_map(&:warnings)
          end
        end
      end
    end
  end
end
