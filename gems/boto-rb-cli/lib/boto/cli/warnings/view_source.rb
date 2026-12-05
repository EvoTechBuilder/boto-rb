# frozen_string_literal: true

require "prism"

module Boto
  module CLI
    module Warnings
      # The web files of a project, read for the web warnings without loading its code. Paths are relative to the
      # project folder, as the Botofile and the generators name them. A page is a file of the endpoints folder whose
      # class is a Boto::PageEndpoint; a component is a file of the components folder; templates are the .html.erb
      # files of the views folder.
      class ViewSource
        RUBY_TREE = "**/*.rb"
        TEMPLATE_TREE = "**/*.html.erb"
        PRIVATE_PREFIX = "_"
        SEGMENT_SEPARATOR = "/"
        PAGE_SUPERCLASS = "Boto::PageEndpoint"

        # Every node of a type in a tree, the root included.
        def self.nodes(node, type)
          found = node.is_a?(type) ? [node] : []
          found + node.compact_child_nodes.flat_map { nodes(_1, type) }
        end

        # Every call node of a tree, the root included.
        def self.calls(node) = nodes(node, Prism::CallNode)

        # A file in a folder whose name starts with _ (_layouts, _components) is private to the views.
        def self.private_path?(relative) = relative.split(SEGMENT_SEPARATOR).any? { _1.start_with?(PRIVATE_PREFIX) }

        def initialize(layout, dir:)
          @layout = layout
          @dir = dir
        end

        def pages = ruby_files_in(:endpoints).select { page?(_1) }

        def components = ruby_files_in(:components)

        # The files that declare the view DSL: the pages and the components.
        def view_ruby_files = [*pages, *components]

        def templates = files(:views, TEMPLATE_TREE)

        def parse(relative) = Prism.parse(read(relative)).value

        def read(relative) = File.read(absolute(relative), encoding: Encoding::UTF_8)

        def absolute(relative) = File.expand_path(relative, @dir)

        private

        def ruby_files_in(kind) = files(kind, RUBY_TREE)

        def files(kind, pattern)
          folder = @layout.folder(kind)
          Dir.glob(pattern, base: File.join(@dir, folder)).sort.map { File.join(folder, _1) }
        end

        def page?(relative)
          self.class.nodes(parse(relative), Prism::ClassNode).any? { _1.superclass&.slice == PAGE_SUPERCLASS }
        end
      end
    end
  end
end
