# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # A condition that knows how to write itself into a Compiler. `|`, `&` and `!` build new conditions.
      class Expression
        OPEN_PAREN = "("
        CLOSE_PAREN = ")"

        def |(other)
          Junction.new(Junction::OR_SQL, self, condition_operand(other))
        end

        def &(other)
          Junction.new(Junction::AND_SQL, self, condition_operand(other))
        end

        def !
          Negation.new(self)
        end

        def write_to(_compiler)
          raise NotImplementedError, "#{self.class} must implement write_to"
        end

        private

        def condition_operand(other)
          return other if other.is_a?(Expression)

          raise ArgumentError, "expected a condition, got #{other.inspect}"
        end
      end
    end
  end
end
