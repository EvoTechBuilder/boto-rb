# frozen_string_literal: true

module Boto
  module Web
    class Renderer
      # Where a component's ERB runs: the component's own names, the helpers, and the children of this render.
      # The class is built once per component (see .subclass); each request only instantiates it.
      class RenderContext
        include Helpers

        # Names are defined on the subclass, so a state called open wins over Kernel#open.
        def self.subclass(component, helpers:, codes:, file:)
          CodeClass.build(self, helpers:, codes:, file:).tap do |context|
            names(component).each { |name| context.define_method(name) { @instance.public_send(name) } }
            context.define_method(:pending?) { |name| @instance.pending?(name) }
          end
        end

        def self.names(component)
          definition = component.definition
          [*definition.state_names, *definition.input_names, *definition.computeds, *component.declared_params.keys]
        end

        # content is the HTML the parent wrote in the component's tag; empty when a block or a browser redraw renders alone.
        def initialize(instance, renderer, content: "")
          @instance = instance
          @renderer = renderer
          @content = content
        end

        # The component's <%= content %>, already HTML: the parent escaped it when it wrote it.
        def content = @content

        # Nil without an invoker, as in a test that renders a component with no app.
        def csrf_token = @instance.invoker&.csrf_token

        # The index comes from the template (see ErbSource#slot_code), so a block renders the same paths.
        def child(selector, inputs, attrs, index, content = "")
          klass = @renderer.component_for(selector)
          @renderer.render_child(klass, inputs:, tag: selector, path: "#{selector}:#{index}", attrs:,
                                        invoker: @instance.invoker, content:)
        end
      end
    end
  end
end
