# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a components folder at the top of the code is a second Components namespace next
      # to the one of views/_components/, so the two would collide. Only warns; the check still passes.
      class ComponentsFolder
        FOLDER = "components"
        SRC_FOLDER = "src"
        MESSAGE = "%<project>s: %<folder>s holds components at the top of the code; move them to " \
                  "views/_components/ (where the Components namespace is loaded)"

        def initialize(project:, layout:)
          @project = project
          @layout = layout
        end

        def warnings
          return [] unless File.directory?(File.join(@layout.source_root, FOLDER))

          [format(MESSAGE, project: @project, folder: shown_folder)]
        end

        private

        def shown_folder = @layout.src? ? File.join(SRC_FOLDER, FOLDER) : FOLDER
      end
    end
  end
end
