# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Boto 3.0 replaces Sequel with its own database layer in boto-rb-data, so code that names Sequel directly
      # stops working then. Only warns; nothing here fails.
      class SequelUsage
        # Read as bytes: under a non-UTF-8 locale a file with accents would raise on the regexp; the patterns are ASCII.
        BINARY = "rb"
        CONSTANT = /\bSequel\b/
        COMMENT_LINE = /\A\s*#/
        RUBY_GLOB = CodeFiles::RUBY_GLOB
        MESSAGE = "%<path>s:%<line>s uses Sequel directly; Boto 3.0 replaces Sequel with its own database " \
                  "layer in boto-rb-data (see proposal 0071)"

        def initialize(project:, dir:)
          @project = project
          @dir = dir
          @layout = Boto::ProjectLayout.new(project, dir: dir)
        end

        def warnings
          (code_files + migration_files).uniq.flat_map { sequel_warnings(it) }
        end

        private

        def code_files = CodeFiles.list(dir: @dir, layout: @layout)

        def migration_files
          Dir.glob(File.join(@layout.folder(:migrations), RUBY_GLOB), base: @dir)
        end

        def sequel_warnings(file)
          path = File.join(@project.path, file)
          File.foreach(File.join(@dir, file), mode: BINARY).with_index(1).filter_map do |line, number|
            format(MESSAGE, path: path, line: number) if sequel_code?(line)
          end
        end

        def sequel_code?(line)
          CONSTANT.match?(line) && !COMMENT_LINE.match?(line)
        end
      end
    end
  end
end
