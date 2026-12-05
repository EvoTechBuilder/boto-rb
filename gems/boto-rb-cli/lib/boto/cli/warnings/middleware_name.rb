# frozen_string_literal: true

require "prism"

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a middleware still named after the solution's old namespace (`Pedidos::RequestId`)
      # stops the boot in 0.29, so it is pointed out before that. Only warns; the check still passes.
      class MiddlewareName
        MESSAGE = "%<project>s: %<file>s:%<line>d defines %<old>s; rename it to %<new>s (0.29)"
        MIDDLEWARES = "Middlewares"
        SCOPE_SEPARATOR = "::"
        ABSOLUTE_PREFIX = "::"
        RUBY_TREE = "**/*.rb"

        def initialize(project:, layout:)
          @project = project
          @layout = layout
        end

        def warnings
          ruby_files.filter_map { warning_for(_1) }
        end

        private

        def ruby_files
          return [] unless File.directory?(@layout.middlewares_root)

          Dir.glob(RUBY_TREE, base: @layout.middlewares_root).sort
        end

        # Only the first offending definition of a file is reported: the rename is the same for all of them.
        def warning_for(relative)
          found = legacy_definition(parse(relative), nil)
          return unless found

          name, line = found
          format(MESSAGE, project: @project.name, file: File.join(@layout.folder(:middlewares), relative),
                          line: line, old: name, new: renamed(name))
        end

        def parse(relative)
          Prism.parse(File.read(File.join(@layout.middlewares_root, relative), encoding: Encoding::UTF_8)).value
        end

        # Walks the nesting too, so `module Pedidos; class RequestId` is found as `Pedidos::RequestId`.
        def legacy_definition(node, scope)
          node.compact_child_nodes.each do |child|
            name = definition_name(child, scope)
            return [name, child.location.start_line] if name && legacy?(name)

            found = legacy_definition(child, name || scope)
            return found if found
          end
          nil
        end

        def definition_name(node, scope)
          return unless node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode)

          own = node.constant_path.slice
          return own.delete_prefix(ABSOLUTE_PREFIX) if own.start_with?(ABSOLUTE_PREFIX)

          scope ? "#{scope}#{SCOPE_SEPARATOR}#{own}" : own
        end

        def legacy?(name)
          name.start_with?(namespace_prefix) &&
            name.delete_prefix(namespace_prefix).split(SCOPE_SEPARATOR).first != MIDDLEWARES
        end

        def renamed(name)
          "#{namespace_prefix}#{MIDDLEWARES}#{SCOPE_SEPARATOR}#{name.delete_prefix(namespace_prefix)}"
        end

        def namespace_prefix
          "#{@project.namespace_name}#{SCOPE_SEPARATOR}"
        end
      end
    end
  end
end
