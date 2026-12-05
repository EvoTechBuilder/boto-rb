# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      class Expression
        # Literals: numbers, strings (with interpolation), symbols, arrays and hashes.
        module Literals
          private

          def number(node)
            result(node.value.to_s, node.is_a?(Prism::IntegerNode) ? :integer : :float)
          end

          # A symbol is a string on the client, like the names of pending? and the keys of a hash.
          def text(node)
            result(JSON.generate(node.unescaped), :string)
          end

          def interpolated(node)
            parts = node.parts.map { |part| template_part(part) }
            return SERVER if parts.any? { |part| part.equal?(SERVER) }

            result("`#{parts.map(&:js).join}`", :string, deps_of(*parts))
          end

          def template_part(part)
            case part
            when Prism::StringNode then result(escape_template(part.unescaped), :string)
            when Prism::EmbeddedStatementsNode then embedded(part)
            else SERVER
            end
          end

          def embedded(part)
            value = visit(part.statements)
            return SERVER if value.equal?(SERVER)

            result("${R.str(#{value.js})}", :string, value.deps)
          end

          def escape_template(text)
            text.gsub(/[\\`]|\$\{/) { |match| "\\#{match}" }
          end

          def array_literal(elements)
            values = visit_all(elements)
            return SERVER unless values

            types = values.map(&:type).uniq
            item = types.size == 1 ? types.first : :any
            result("[#{values.map(&:js).join(", ")}]", [:list, item], deps_of(*values))
          end

          # Keys are strings or symbols; the JavaScript key is always the quoted name.
          def object_literal(elements)
            keys = elements.map { |pair| literal_key(pair) }
            return SERVER if keys.include?(nil)

            values = visit_all(elements.map(&:value))
            return SERVER unless values

            fields = keys.zip(values).map { |key, value| "#{JSON.generate(key)}: #{value.js}" }
            result("{#{fields.join(", ")}}", :hash, deps_of(*values))
          end

          def literal_key(pair)
            key = pair.key if pair.is_a?(Prism::AssocNode)
            key.unescaped if key.is_a?(Prism::StringNode) || key.is_a?(Prism::SymbolNode)
          end
        end
      end
    end
  end
end
