# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a top-level folder that is neither a default nor a declared code
      # folder is still loaded, as a namespace of the project. Only warns; the check still passes.
      class LoadedFolders
        MESSAGE = "%<project>s: %<folder>s/ is loaded as %<namespace>s (0.28); " \
                  "add it to paths ignore: if it is not code"
        # Folders a template creates as a namespace of their own: the web template's helpers/ is Projeto::Helpers.
        TEMPLATE_NAMESPACES = { web: %w[helpers] }.freeze
        # Folders that `boto generate job` and `boto generate step` create, in any project.
        JOB_NAMESPACES = %w[jobs steps readers processors writers].freeze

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
          @layout.source_dirs.reject { declared?(it) }.select { |folder| @layout.ruby_files?(folder) }
        end

        # A declared folder such as domain/models is loaded through its parent, so the parent is not unlisted.
        def declared?(folder)
          declared_folders.any? { |declared| declared == folder || declared.start_with?("#{folder}/") }
        end

        def declared_folders
          [*(ProjectLayout::CODE_KINDS + [:migrations]).map { |kind| @layout.folder(kind) }, *namespaces]
        end

        def namespaces
          prefix = @layout.src? ? ProjectLayout::SRC_PREFIX : ""
          [*JOB_NAMESPACES, *TEMPLATE_NAMESPACES[@project.template]].map { "#{prefix}#{it}" }
        end

        def namespace_of(folder)
          "#{@project.namespace_name}::#{Boto::Project.namespace_for(namespace_path(folder))}"
        end

        # In the src layout the namespace is the folder's name under src/, as the loader names it.
        def namespace_path(folder)
          @layout.src? ? folder.delete_prefix(ProjectLayout::SRC_PREFIX) : folder
        end
      end
    end
  end
end
