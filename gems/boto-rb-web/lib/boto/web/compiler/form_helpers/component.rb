# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      class FormHelpers
        # A field drawn by a component (as: "selector") instead of the native element. The tag gets the field's model
        # and only the props the component declares; a value bound to a state of the view is a Binding, not a literal.
        class Component
          # A prop whose value is the name of a state, written as [prop]="state".
          Binding = Data.define(:source)

          attr_reader :selector

          def initialize(selector, registry:)
            @selector = selector
            @registry = registry
            @component = registry.component_for(selector) or raise Invalid, "as: #{selector.inspect} is not a component"
            @props = @component.definition.input_names.map(&:to_s)
          end

          # A component with no model that renders <%= content %> takes the native element as its content instead.
          def wraps?
            @component.definition.model_name.nil? && accepts_content?
          end

          # The attributes of a field's tag: the model, the error state and the props the component declares.
          def field(form, field, native, options: nil)
            check_model!
            pairs = native.merge("error" => Binding.new(form.field_error_state(field).to_s))
            pairs["options"] = Binding.new(options.name.to_s) if options
            { "[(model)]" => field.name.to_s }.merge(props(pairs))
          end

          # The props of a tag that takes no model, such as f.submit's: the ones the component declares.
          def props(pairs)
            pairs.each_with_object({}) do |(key, value), attrs|
              attrs.merge!(prop(key, value)) if @props.include?(key) && value
            end
          end

          # f.submit's text is the component's content, so its template has to render <%= content %>.
          def check_content!
            return if accepts_content?

            raise Invalid, "as: #{@selector} has no <%= content %>, so f.submit cannot put its text in it"
          end

          private

          def check_model!
            return if @component.definition.model_name

            raise Invalid, "as: #{@selector} has no model and no <%= content %>, so it cannot take a field"
          end

          def accepts_content?
            path = @registry.template_path(@component)
            File.file?(path) && ContentCheck.accepted?(path)
          end

          # A boolean is a bound true, since a bare attribute would reach the component as an empty text.
          def prop(key, value)
            case value
            when Binding then { "[#{key}]" => value.source }
            when true then { "[#{key}]" => "true" }
            else { key => value }
            end
          end
        end
      end
    end
  end
end
