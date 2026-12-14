# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      module StorageConfig
        # A model with a Boto::Attachment field needs a storage service. Libraries are left out: the HTTP project
        # that owns the data is the one that needs the storage. Only warns.
        class AttachmentWithoutStorage
          ATTACHMENT = "Boto::Attachment"
          RUBY_TREE = "**/*.rb"
          MESSAGE = "%<name>s: %<folder>s uses Boto::Attachment, but there is no config/storage.yml to keep the files"

          def initialize(project:, dir:)
            @project = project
            @dir = dir
            @layout = Boto::ProjectLayout.new(project, dir: dir)
          end

          def warnings
            return [] unless Boto::Templates.database?(@project.template) && attachment_model?

            [format(MESSAGE, name: @project.name, folder: @layout.folder(:models))]
          end

          private

          def attachment_model?
            models_dir = File.join(@dir, @layout.folder(:models))
            Dir.glob(RUBY_TREE, base: models_dir).any? do |file|
              File.read(File.join(models_dir, file), encoding: Encoding::UTF_8).include?(ATTACHMENT)
            end
          end
        end
      end
    end
  end
end
