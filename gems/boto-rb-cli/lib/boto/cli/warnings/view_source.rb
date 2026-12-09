# frozen_string_literal: true

require "prism"

module Boto
  module CLI
    module Warnings
      # The web files of a project, read for the web warnings without loading its code. Paths are relative to the
      # project folder, as the Botofile and the generators name them. A view is a Ruby file of the views folder (its
      # class is a Boto::View); its endpoint is the file that mirrors it in endpoints/; a component is a file of the
      # components folder; templates are the .html.erb files of the views folder.
      class ViewSource
        RUBY_TREE = "**/*.rb"
        TEMPLATE_TREE = "**/*.html.erb"
        PRIVATE_PREFIX = "_"
        SEGMENT_SEPARATOR = "/"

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

        def views = ruby_files_in(:views)

        def components = ruby_files_in(:components)

        # The files that declare the view DSL: the views and the components.
        def view_ruby_files = [*views, *components]

        def templates = files(:views, TEMPLATE_TREE)

        # The endpoint that mirrors a view (views/x/y.rb -> endpoints/x/y.rb), or nil when the file is not there.
        def endpoint_of(view)
          endpoint = @layout.endpoint_for_view(absolute(view))
          relative = endpoint&.delete_prefix(File.join(@dir, ""))
          relative if relative && File.file?(endpoint)
        end

        def parse(relative) = Prism.parse(read(relative)).value

        def read(relative) = File.read(absolute(relative), encoding: Encoding::UTF_8)

        def absolute(relative) = File.expand_path(relative, @dir)

        private

        def ruby_files_in(kind) = files(kind, RUBY_TREE)

        def files(kind, pattern)
          folder = @layout.folder(kind)
          Dir.glob(pattern, base: File.join(@dir, folder)).sort.map { File.join(folder, _1) }
        end
      end
    end
  end
end
