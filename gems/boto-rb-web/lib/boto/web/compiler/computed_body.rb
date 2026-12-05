# frozen_string_literal: true

require "prism"

module Boto
  module Web
    module Compiler
      # The single expression of a computed method, found in its source file by line, or nil.
      # A body with more statements stays on the server: the earlier ones would be lost in JS.
      module ComputedBody
        module_function

        def of(component_class, name)
          return unless component_class.method_defined?(name)

          path, line = component_class.instance_method(name).source_location
          return unless path

          definition = find_def(Prism.parse_file(path).value, name, line)
          last_expression(definition)
        end

        def find_def(node, name, line)
          return node if node.is_a?(Prism::DefNode) && node.name == name && node.location.start_line == line

          node.compact_child_nodes.each do |child|
            found = find_def(child, name, line)
            return found if found
          end
          nil
        end

        def last_expression(definition)
          body = definition&.body
          body.is_a?(Prism::StatementsNode) && body.body.size == 1 ? body.body.first : nil
        end
      end
    end
  end
end
