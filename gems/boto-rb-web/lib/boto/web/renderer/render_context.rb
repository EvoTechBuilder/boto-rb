# frozen_string_literal: true

module Boto
  module Web
    class Renderer
      # Where a component's ERB runs: the component's own names, the helpers, and the children of this render.
      class RenderContext
        include Helpers

        def initialize(instance, renderer)
          @instance = instance
          @renderer = renderer
          renderer.helpers.each { extend(_1) }
          delegate_names
        end

        def run(code) = instance_eval(code)

        # The index comes from the template (see ErbSource#slot_code), so a block renders the same paths.
        def child(selector, inputs, attrs, index)
          klass = @renderer.component_for(selector)
          @renderer.render_child(klass, inputs:, tag: selector, path: "#{selector}:#{index}", attrs:)
        end

        private

        # Names are defined on this object, so a state called open wins over Kernel#open.
        def delegate_names
          definition = @instance.class.definition
          names = [*definition.state_names, *definition.input_names, *definition.computeds,
                   *@instance.class.declared_params.keys]
          names.each { |name| define_singleton_method(name) { @instance.public_send(name) } }
          define_singleton_method(:pending?) { |name| @instance.pending?(name) }
        end
      end
    end
  end
end
