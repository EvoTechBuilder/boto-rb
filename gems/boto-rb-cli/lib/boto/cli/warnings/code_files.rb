# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # The Ruby files that are a project's code, relative to its folder: under src/ when it has one, otherwise the
      # whole project without its tests.
      module CodeFiles
        RUBY_GLOB = "**/*.rb"
        TEST_PREFIX = "test/"

        def self.list(dir:, layout:)
          return Dir.glob(File.join(Boto::ProjectLayout::SRC_FOLDER, RUBY_GLOB), base: dir) if layout.src?

          Dir.glob(RUBY_GLOB, base: dir).reject { it.start_with?(TEST_PREFIX) }
        end
      end
    end
  end
end
