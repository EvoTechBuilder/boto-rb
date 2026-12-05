# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      class Expression
        # Lists: size and emptiness, first and last, and the block methods that run as arrows on the client.
        module Collections
          LIST_SIZES = %i[size length count].freeze
          FILTERS = { select: "R.select", filter: "R.select", reject: "R.reject" }.freeze
          SORTABLE = %i[integer float string].freeze

          private

          def list_nullary(base, name)
            element = TypeMap.element(base.type)
            case name
            when *LIST_SIZES then result("#{base.js}.length", :integer, base.deps)
            when :empty?, :none? then result("(#{base.js}.length === 0)", :boolean, base.deps)
            when :any? then result("(#{base.js}.length > 0)", :boolean, base.deps)
            when :first, :last then result("R.#{name}(#{base.js})", element, base.deps)
            when :sum then sum_of(base.js, element, base.deps)
            else SERVER
            end
          end

          def list_include(base, arg)
            result("R.include(#{base.js}, #{arg.js})", :boolean, deps_of(base, arg))
          end

          def list_block(base, name, args, block)
            return SERVER unless TypeMap.list_type?(base.type) && args.empty?

            element = TypeMap.element(base.type)
            fn = arrow(block, element)
            return SERVER if fn.equal?(SERVER)

            block_call(base, name, fn, element)
          end

          def block_call(base, name, fn, element)
            deps = deps_of(base, fn)
            case name
            when :map then result("R.map(#{base.js}, #{fn.js})", [:list, fn.type], deps)
            when *FILTERS.keys then result("#{FILTERS[name]}(#{base.js}, #{fn.js})", base.type, deps)
            when :find then result("R.find(#{base.js}, #{fn.js})", element, deps)
            when :count then result("R.count(#{base.js}, #{fn.js})", :integer, deps)
            when :any?, :all?, :none? then result("R.#{name.to_s.chomp("?")}(#{base.js}, #{fn.js})", :boolean, deps)
            when :sum then sum_of("R.map(#{base.js}, #{fn.js})", fn.type, deps)
            when :sort_by then sort_by(base, fn, deps)
            else SERVER
            end
          end

          # Decimals sum in the runtime; integers and floats sum as numbers.
          def sum_of(list_js, value_type, deps)
            case value_type
            when :decimal then result("D.sum(#{list_js})", :decimal, deps)
            when :integer, :float then result("R.sum(#{list_js})", value_type, deps)
            else SERVER
            end
          end

          def sort_by(base, fn, deps)
            return SERVER unless SORTABLE.include?(fn.type)

            result("R.sortBy(#{base.js}, #{fn.js})", base.type, deps)
          end

          # The Ruby block as a JavaScript arrow, with its body's type; SERVER when the body is not in the subset.
          def arrow(block, element)
            return symbol_arrow(block, element) if block.is_a?(Prism::BlockArgumentNode)

            param = block_param(block)
            return SERVER if param.nil? || JS_RESERVED.include?(param.to_s)

            body = Expression.new(@scope.with_local(param, element)).visit(block.body)
            return SERVER if body.equal?(SERVER)

            lambda_result(param.to_s, body)
          end

          # `&:price` is the same as `{ |x| x.price }`.
          def symbol_arrow(block, element)
            return SERVER unless block.expression.is_a?(Prism::SymbolNode)

            body = member_call(result("x", element), block.expression.unescaped.to_sym, [], nil)
            return SERVER if body.equal?(SERVER)

            lambda_result("x", body)
          end

          def lambda_result(param, body)
            js = body.js.start_with?("{") ? "(#{body.js})" : body.js
            result("(#{param}) => #{js}", body.type, body.deps)
          end

          def block_param(block)
            case block.parameters
            when nil, Prism::ItParametersNode then :it
            when Prism::NumberedParametersNode then block.parameters.maximum == 1 ? :_1 : nil
            when Prism::BlockParametersNode then single_required(block.parameters)
            end
          end

          def single_required(block_params)
            requireds = block_params.parameters ? block_params.parameters.requireds : []
            return unless requireds.size == 1 && requireds.first.is_a?(Prism::RequiredParameterNode)

            requireds.first.name
          end
        end
      end
    end
  end
end
