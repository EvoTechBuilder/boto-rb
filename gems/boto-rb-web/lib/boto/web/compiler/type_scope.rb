# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      # The names an expression can read in a component: states, inputs, computeds and block locals.
      # Locals win over component names. Computed types are inferred once and shared by the scopes of a component.
      # helpers are the names of the project's client helpers, which the expression calls in the browser.
      class TypeScope
        # Placeholder while a computed is inferred: a computed that reads itself stays on the server.
        INFERRING = :server

        def initialize(component_class, locals: {}, cache: {}, helpers: [])
          @component = component_class
          @locals = locals
          @cache = cache
          @helpers = helpers
        end

        # component_class is nil for a client helper, which reads its params only.
        def lookup(name)
          return { kind: :local, type: @locals[name] } if @locals.key?(name)

          component_entry(name) if @component
        end

        def client_helper?(name) = @helpers.include?(name)

        def with_local(name, type)
          TypeScope.new(@component, locals: @locals.merge(name => type), cache: @cache, helpers: @helpers)
        end

        private

        def component_entry(name)
          definition = @component.definition
          return { kind: :state, type: declared_type(definition.states[name]) } if definition.states.key?(name)
          return { kind: :input, type: declared_type(definition.inputs[name]) } if definition.inputs.key?(name)
          return param_entry(name) if @component.declared_params.key?(name)
          return { kind: :computed, type: computed_type(name) } if definition.computeds.include?(name)

          nil
        end

        def declared_type(item) = TypeMap.of(item.declared_type)

        # A view's param is read like an input, typed by the declaration the view keeps.
        def param_entry(name) = { kind: :input, type: TypeMap.of(@component.declared_params.fetch(name)) }

        def computed_type(name)
          return @cache[name] if @cache.key?(name)

          @cache[name] = INFERRING
          @cache[name] = infer(name)
        end

        # Computed bodies see the component, never the block locals of the place that reads them.
        def infer(name)
          node = ComputedBody.of(@component, name)
          return INFERRING unless node

          result = Expression.compile_node(node, TypeScope.new(@component, cache: @cache, helpers: @helpers))
          result.equal?(Expression::SERVER) ? INFERRING : result.type
        end
      end
    end
  end
end
