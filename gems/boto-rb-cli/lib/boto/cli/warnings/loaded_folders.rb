# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a top-level folder that is neither a default nor a declared code
      # folder is still loaded, as a namespace of the project. Only warns; the check still passes.
      class LoadedFolders
        MESSAGE = "%<project>s: %<folder>s/ is loaded as %<namespace>s (0.28); " \
                  "add it to paths ignore: if it is not code"

        def initialize(project:, layout:)
          @project = project
          @layout = layout
        end

        def warnings
          unlisted_folders.map do |folder|
            format(MESSAGE, project: @project.name, folder: folder, namespace: namespace_of(folder))
          end
        end

        private

        def unlisted_folders
          # An empty folder (the .keep the templates create) loads nothing, so it is not worth a warning.
          (@layout.source_dirs - declared_folders).select { |folder| @layout.ruby_files?(folder) }
        end

        # A declared folder such as domain/models is loaded through its parent, so the parent is not unlisted.
        def declared_folders
          (ProjectLayout::CODE_KINDS + [:migrations]).map { |kind| @layout.folder(kind).split("/").first }
        end

        def namespace_of(folder)
          "#{@project.namespace_name}::#{Boto::Project.namespace_for(folder)}"
        end
      end
    end
  end
end
