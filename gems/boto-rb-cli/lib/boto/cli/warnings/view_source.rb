# frozen_string_literal: true

require "prism"

module Boto
  module CLI
    module Warnings
      # The files of a web project's views folder, read once for the web warnings. A page is a .rb file outside the
      # private folders (_components, _layouts...); the paths here are relative to the views folder.
      class ViewSource
        RUBY_TREE = "**/*.rb"
        TEMPLATE_TREE = "**/*.html.erb"
        PRIVATE_PREFIX = "_"
        SEGMENT_SEPARATOR = "/"

        # Every call node of a tree, the root included.
        def self.calls(node)
          found = node.is_a?(Prism::CallNode) ? [node] : []
          found + node.compact_child_nodes.flat_map { calls(_1) }
        end

        def initialize(layout)
          @layout = layout
        end

        def ruby_files = glob(RUBY_TREE)

        def pages = ruby_files.reject { private_path?(_1) }

        def templates = glob(TEMPLATE_TREE)

        def parse(relative) = Prism.parse(read(relative)).value

        def read(relative) = File.read(File.join(@layout.views_root, relative))

        # The path shown in a message: from the project folder, as the Botofile and the generators name it.
        def display(relative) = File.join(@layout.folder(:views), relative)

        private

        def glob(pattern) = Dir.glob(pattern, base: @layout.views_root).sort

        def private_path?(relative) = relative.split(SEGMENT_SEPARATOR).any? { _1.start_with?(PRIVATE_PREFIX) }
      end
    end
  end
end
