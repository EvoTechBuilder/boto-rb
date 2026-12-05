# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      class Expression
        # Ruby truthiness (only nil and false are falsy), and/or, ternary, `!` and writes to states.
        module Logic
          private

          def logical(node, helper)
            parts = visit_all([node.left, node.right])
            return SERVER unless parts

            left, right = parts
            result("#{helper}(#{left.js}, () => #{right.js})", union_type(left.type, right.type), deps_of(*parts))
          end

          def ternary(node)
            return SERVER unless node.if_keyword_loc.nil? && node.subsequent.is_a?(Prism::ElseNode)

            parts = visit_all([node.predicate, node.statements, node.subsequent.statements])
            return SERVER unless parts

            condition, yes, no = parts
            result("(R.t(#{condition.js}) ? #{yes.js} : #{no.js})", union_type(yes.type, no.type), deps_of(*parts))
          end

          def negation(node)
            operand = visit(node.receiver)
            return SERVER if operand.equal?(SERVER)

            result("!R.t(#{operand.js})", :boolean, operand.deps)
          end

          # Only a state can be written, and only where the caller allows it (events, not render).
          def assignment(node)
            return SERVER unless @assignment && state?(node.name)

            value = Expression.compile_node(node.value, @scope)
            return SERVER if value.equal?(SERVER)

            result("$.#{node.name} = #{value.js}", value.type, value.deps)
          end

          def state?(name) = @scope.lookup(name)&.fetch(:kind) == :state

          def union_type(left, right) = left == right ? left : :any
        end
      end
    end
  end
end
