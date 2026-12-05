# frozen_string_literal: true

require "prism"

module Boto
  module Web
    module Compiler
      class Analysis
        # The names a Ruby source reads, found by walking the Prism tree. It works on sources that do not
        # compile too: a block's deps come from its text, not from its JavaScript.
        module Deps
          READABLE = %i[state input computed].freeze

          module_function

          # The component's states, inputs and computeds the source reads (block locals shadow them).
          def of(source, scope)
            reads(source).select { READABLE.include?(scope.lookup(_1)&.fetch(:kind)) }.uniq
          end

          # The block locals (of the names given) the source reads.
          def locals_used(source, names)
            reads(source).select { names.include?(_1) }.uniq
          end

          def reads(source)
            names = []
            collect(Prism.parse(source).value, names)
            names
          end

          def collect(node, names)
            names << node.name if plain_read?(node)
            node.compact_child_nodes.each { collect(_1, names) }
          end

          def plain_read?(node)
            return true if node.is_a?(Prism::LocalVariableReadNode)

            node.is_a?(Prism::CallNode) && node.receiver.nil? && node.arguments.nil? && node.block.nil?
          end
        end
      end
    end
  end
end
