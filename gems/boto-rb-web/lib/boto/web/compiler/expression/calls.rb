# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      class Expression
        # Method calls: bare names, `pending?` and the client helpers, and calls on a value (fields, operators, ...).
        module Calls
          HELPERS = Boto::Web::Helpers::NAMES
          IDENTIFIER = /\A[a-z_][a-z0-9_]*\z/
          CSRF_TOKEN = :csrf_token
          CSRF_JS = "R.csrf()"

          private

          def call(node)
            return bare_call(node) unless node.receiver
            return negation(node) if node.name == :!

            base = visit(node.receiver)
            return SERVER if base.equal?(SERVER)
            return event_field(base, node) if event_base?(node.receiver, base)

            member_call(base, node.name, arguments_of(node), node.block)
          end

          def bare_call(node)
            return plain_name(node.name) if plain?(node)
            return SERVER if node.block || node.arguments.nil?

            args = node.arguments.arguments
            return pending(args) if node.name == :pending?
            return helper(node.name, args) if HELPERS.include?(node.name) || @scope.client_helper?(node.name)

            SERVER
          end

          # A name is a local or a component name first; without either, the csrf token or a client helper.
          def plain_name(name)
            return read_name(name) if @scope.lookup(name)
            return result(CSRF_JS, :string) if name == CSRF_TOKEN
            return client_helper(name, []) if @scope.client_helper?(name)

            read_name(name)
          end

          def pending(args)
            unless args.size == 1 && (args.first.is_a?(Prism::SymbolNode) || args.first.is_a?(Prism::StringNode))
              return SERVER
            end

            result("$.$pending(#{JSON.generate(args.first.unescaped)})", :boolean)
          end

          def helper(name, args)
            return client_helper(name, args) unless HELPERS.include?(name)

            values = visit_all(args)
            return SERVER unless values

            result("H.#{name}(#{values.map(&:js).join(', ')})", :string, deps_of(*values))
          end

          # The browser's copy takes positional arguments only, and its type is unknown, so nothing is operated on it.
          def client_helper(name, args)
            return SERVER if args.any?(Prism::KeywordHashNode)

            values = visit_all(args)
            return SERVER unless values

            result("P.#{name}(#{values.map(&:js).join(', ')})", :any, deps_of(*values))
          end

          def plain?(node) = node.arguments.nil? && node.block.nil?

          def arguments_of(node) = node.arguments ? node.arguments.arguments : []

          # `event` is a local of type :any, so `event.value` reads the DOM event's field as it is.
          def event_base?(receiver, base)
            base.type == :any && bare_name(receiver) == :event
          end

          def bare_name(node)
            case node
            when Prism::LocalVariableReadNode then node.name
            when Prism::CallNode then node.name if node.receiver.nil? && plain?(node)
            end
          end

          def event_field(base, node)
            return SERVER unless plain?(node) && IDENTIFIER.match?(node.name.to_s)

            result("#{base.js}.#{node.name}", :any, base.deps)
          end

          def member_call(base, name, args, block)
            return SERVER unless TypeMap.operable?(base.type)
            return list_block(base, name, args, block) if block
            return nullary(base, name) if args.empty?

            with_args(base, name, args)
          end

          def nullary(base, name)
            case name
            when :nil? then result("(#{base.js} == null)", :boolean, base.deps)
            when :to_s then to_text(base)
            else typed_nullary(base, name)
            end
          end

          def to_text(base)
            return SERVER unless TypeMap.scalar?(base.type)

            result("R.str(#{base.js})", :string, base.deps)
          end

          def typed_nullary(base, name)
            return field(base, name) if TypeMap.schema_type?(base.type)
            return list_nullary(base, name) if TypeMap.list_type?(base.type)
            return string_nullary(base, name) if base.type == :string

            SERVER
          end

          # A name that is not a field of the schema is an error, found at boot instead of in the browser.
          def field(base, name)
            return SERVER unless IDENTIFIER.match?(name.to_s)

            schema = base.type[1]
            found = schema.fields.find { |candidate| candidate.name == name }
            raise Error, "#{name} is not a field of #{schema.name}" unless found

            result("#{base.js}.#{name}", TypeMap.of(found.declared_type), base.deps)
          end

          def with_args(base, name, args)
            values = visit_all(args)
            return SERVER unless values && values.size == 1

            one_arg(base, name, values.first)
          end

          def one_arg(base, name, arg)
            return operator(base, name, arg) if Operators::NAMES.include?(name)
            return list_include(base, arg) if name == :include? && TypeMap.list_type?(base.type)
            return string_affix(base, name, arg) if base.type == :string

            SERVER
          end
        end
      end
    end
  end
end
