# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      # The names an expression can read in a component: states, inputs, computeds and block locals.
      # Locals win over component names. Computed types are inferred once and shared by the scopes of a component.
      class TypeScope
        # Placeholder while a computed is inferred: a computed that reads itself stays on the server.
        INFERRING = :server

        def initialize(component_class, locals: {}, cache: {})
          @component = component_class
          @locals = locals
          @cache = cache
        end

        def lookup(name)
          definition = @component.definition
          if @locals.key?(name) then { kind: :local, type: @locals[name] }
          elsif definition.states.key?(name) then { kind: :state, type: TypeMap.of(definition.states[name].declared_type) }
          elsif definition.inputs.key?(name) then { kind: :input, type: TypeMap.of(definition.inputs[name].declared_type) }
          elsif definition.computeds.include?(name) then { kind: :computed, type: computed_type(name) }
          end
        end

        def with_local(name, type)
          TypeScope.new(@component, locals: @locals.merge(name => type), cache: @cache)
        end

        private

        def computed_type(name)
          return @cache[name] if @cache.key?(name)

          @cache[name] = INFERRING
          @cache[name] = infer(name)
        end

        # Computed bodies see the component, never the block locals of the place that reads them.
        def infer(name)
          node = ComputedBody.of(@component, name)
          return INFERRING unless node

          result = Expression.compile_node(node, TypeScope.new(@component, cache: @cache))
          result.equal?(Expression::SERVER) ? INFERRING : result.type
        end
      end
    end
  end
end
