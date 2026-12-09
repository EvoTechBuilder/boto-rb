# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a file at the top of a web project's src/assets/ that the project does not serve.
      # Subfolders are not served, and application.css has its own route. Read from the folder, without loading the code.
      # Only warns; the check still passes.
      class UnservedAsset
        MESSAGE = "%<project>s: %<file>s is not served (web projects serve lowercase names ending in %<extensions>s " \
                  "from %<folder>s)"
        # Mirrors Boto::Web::ProjectAssets (boto-rb-web): the names a web project serves from src/assets/.
        SERVED_EXTENSIONS = %w[svg png jpg jpeg gif webp avif ico woff2].freeze
        SERVED_NAME = /\A[a-z0-9_-]+\.(?:#{SERVED_EXTENSIONS.join("|")})\z/
        HIDDEN_PREFIX = "."
        EXTENSIONS_TEXT = "#{SERVED_EXTENSIONS[0...-1].join(", ")} and #{SERVED_EXTENSIONS.last}".freeze
        STYLESHEET = "application.css"

        def initialize(project:, dir:, layout:)
          @project = project
          @dir = dir
          @layout = layout
        end

        def warnings = unserved_names.map { message(_1) }

        private

        def unserved_names
          return [] unless File.directory?(assets_root)

          Dir.children(assets_root).sort.reject { _1.start_with?(HIDDEN_PREFIX) || served?(_1) }
             .select { File.file?(asset_file(_1)) }
        end

        def served?(name) = name == STYLESHEET || SERVED_NAME.match?(name)

        def message(name)
          format(MESSAGE, project: @project, file: relative(asset_file(name)), extensions: EXTENSIONS_TEXT,
                          folder: relative(assets_root))
        end

        def assets_root = @layout.assets_root

        def asset_file(name) = File.join(assets_root, name)

        def relative(path) = path.delete_prefix(File.join(@dir, ""))
      end
    end
  end
end
