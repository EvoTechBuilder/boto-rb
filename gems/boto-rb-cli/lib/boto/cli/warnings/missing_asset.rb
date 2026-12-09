# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Failure for `boto check`: a layout asks asset_path for a file that is not at the top of src/assets/, so the
      # page would point to a file that is never served (missing, or with a name the server refuses). One per use. Read from the files, without loading the code.
      class MissingAsset
        MESSAGE = "%<project>s: %<file>s:%<line>s asks asset_path(\"%<name>s\"), but %<asset>s is not served (missing, or a name the server refuses)"
        # A literal name in asset_path("...") or asset_path('...'); an interpolated name is not checked.
        CALL = /asset_path\(\s*["'](?<name>[^"'#\n]+)["']/
        LAYOUT_PATTERN = "*.html.erb"

        # The web projects among projects, each checked against its own layouts and assets.
        def self.for_projects(projects, root:)
          projects.select { Boto::Templates.web?(_1.template) }
                  .flat_map { new(project: _1, dir: File.join(root, _1.path)).warnings }
        end

        def initialize(project:, dir:)
          @project = project
          @dir = dir
        end

        def warnings = layout_files.flat_map { missing_in(_1) }

        private

        def layout = @layout ||= Boto::ProjectLayout.new(@project, dir: @dir)

        def layout_files
          Dir.glob(LAYOUT_PATTERN, base: layout.layouts_root).sort.map { File.join(layout.layouts_root, _1) }
        end

        def missing_in(file)
          File.foreach(file, encoding: Encoding::UTF_8).with_index(1).flat_map do |line, number|
            line.scan(CALL).flatten.reject { served?(_1) }.map { message(file, number, _1) }
          end
        end

        def served?(name) = UnservedAsset::SERVED_NAME.match?(name) && File.file?(asset_file(name))

        def message(file, line, name)
          format(MESSAGE, project: @project.name, file: relative(file), line:, name:, asset: relative(asset_file(name)))
        end

        def asset_file(name) = File.join(layout.assets_root, name)

        def relative(path) = path.delete_prefix(File.join(@dir, ""))
      end
    end
  end
end
