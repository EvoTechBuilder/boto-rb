# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      class FormHelpers
        # One argument of a form tag, read at boot: a literal, a hash of literals, or a reference to a constant or to a
        # state of the view. Nothing in the template runs during the compilation.
        module Value
          Reference = Data.define(:kind, :name)
          KEY_NODES = [Prism::SymbolNode, Prism::StringNode].freeze

          module_function

          def read(node, view)
            case node
            when Prism::StringNode then node.unescaped
            when Prism::SymbolNode then node.unescaped.to_sym
            when Prism::IntegerNode then node.value
            when Prism::TrueNode then true
            when Prism::FalseNode then false
            when Prism::NilNode then nil
            when Prism::HashNode, Prism::KeywordHashNode then read_hash(node, view)
            when Prism::ConstantReadNode, Prism::ConstantPathNode then Reference.new(kind: :constant, name: node.slice)
            when Prism::CallNode then read_state(node, view)
            else refuse(node)
            end
          end

          def read_hash(node, view)
            node.elements.to_h do |pair|
              refuse(pair) unless pair.is_a?(Prism::AssocNode) && KEY_NODES.include?(pair.key.class)

              [pair.key.unescaped, read(pair.value, view)]
            end
          end

          def read_state(node, view)
            name = node.name
            return Reference.new(kind: :state, name:) if plain?(node) && view.definition.states.key?(name)

            refuse(node)
          end

          def plain?(node) = node.receiver.nil? && node.arguments.nil? && node.block.nil?

          def refuse(node) = raise(Invalid, "#{node.slice} is not a literal, a constant or a state")
        end
      end
    end
  end
end
