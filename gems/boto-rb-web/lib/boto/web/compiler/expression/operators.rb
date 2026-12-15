# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      class Expression
        # Binary operators. Decimals go through the runtime (D.*) and never through floats; integer division and
        # modulo through R.div and R.mod, which round as Ruby does. Float and decimal division stay on the server.
        module Operators
          NAMES = %i[== != < > <= >= + - * / %].freeze
          EQUALITY = %i[== !=].freeze
          ORDERING_JS = { :< => "<", :> => ">", :<= => "<=", :>= => ">=" }.freeze
          ORDERING_DECIMAL = { :< => "D.lt", :> => "D.gt", :<= => "D.lte", :>= => "D.gte" }.freeze
          ARITHMETIC_DECIMAL = { :+ => "D.add", :- => "D.sub", :* => "D.mul" }.freeze
          INTEGER_DIVISION = { :/ => "R.div", :% => "R.mod" }.freeze
          NUMERIC = %i[integer float].freeze
          DECIMAL_OPERAND = %i[decimal integer].freeze

          private

          def operator(left, name, right)
            return SERVER unless TypeMap.operable?(right.type)
            return equality(name, left, right) if EQUALITY.include?(name)
            return ordering(name, left, right) if ORDERING_JS.key?(name)

            arithmetic(name, left, right)
          end

          def equality(name, left, right)
            js = equal_js(left, right)
            return SERVER unless js

            result(name == :!= ? "!#{js}" : js, :boolean, deps_of(left, right))
          end

          def equal_js(left, right)
            return "D.eq(#{decimal_arg(left)}, #{decimal_arg(right)})" if decimal_operands?(left, right)
            return if decimal_involved?(left, right)

            "R.eq(#{left.js}, #{right.js})"
          end

          def ordering(name, left, right)
            js = ordering_js(name, left, right)
            return SERVER unless js

            result(js, :boolean, deps_of(left, right))
          end

          def ordering_js(name, left, right)
            return "#{ORDERING_DECIMAL[name]}(#{decimal_arg(left)}, #{decimal_arg(right)})" if decimal_operands?(left,
                                                                                                                 right)
            return "(#{left.js} #{ORDERING_JS[name]} #{right.js})" if numeric?(left) && numeric?(right)

            nil
          end

          def arithmetic(name, left, right)
            return integer_division(name, left, right) if INTEGER_DIVISION.key?(name)

            deps = deps_of(left, right)
            if decimal_operands?(left, right)
              result("#{ARITHMETIC_DECIMAL[name]}(#{decimal_arg(left)}, #{decimal_arg(right)})", :decimal, deps)
            elsif name == :+ && left.type == :string && right.type == :string
              result("(#{left.js} + #{right.js})", :string, deps)
            elsif numeric?(left) && numeric?(right)
              result("(#{left.js} #{name} #{right.js})", numeric_type(left, right), deps)
            else
              SERVER
            end
          end

          def integer_division(name, left, right)
            return SERVER unless left.type == :integer && right.type == :integer

            result("#{INTEGER_DIVISION[name]}(#{left.js}, #{right.js})", :integer, deps_of(left, right))
          end

          def decimal_operands?(left, right)
            types = [left.type, right.type]
            types.include?(:decimal) && types.all? { |type| DECIMAL_OPERAND.include?(type) }
          end

          def decimal_involved?(left, right) = [left.type, right.type].include?(:decimal)

          # An integer becomes a decimal with scale 0; the runtime takes the rest as it is.
          def decimal_arg(value) = value.type == :integer ? "D.from(#{value.js})" : value.js

          def numeric?(value) = NUMERIC.include?(value.type)

          def numeric_type(left, right) = left.type == :integer && right.type == :integer ? :integer : :float
        end
      end
    end
  end
end
