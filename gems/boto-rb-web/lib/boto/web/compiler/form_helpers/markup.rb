# frozen_string_literal: true

require "cgi"

module Boto
  module Web
    module Compiler
      class FormHelpers
        # The HTML of each helper of one form. The defaults come first and the call's options override them.
        class Markup
          # The helpers that take as: "selector" to be drawn by a component instead of the native element.
          COMPONENT_HELPERS = %i[input textarea select checkbox submit].freeze

          def initialize(form, view, registry: Boto::Web::Registry.new)
            @form = form
            @view = view
            @registry = registry
          end

          def helper(call)
            return component(call) if COMPONENT_HELPERS.include?(call.name) && call.options.key?("as")

            native(call)
          end

          # The browser sends the form through its action; without JavaScript there is no POST to the endpoint yet.
          def form_open(action, options)
            base = { "method" => "post", "(submit.prevent)" => action.to_s }
            token = attributes("type" => "hidden", "name" => "authenticity_token", "[attr.value]" => "csrf_token")
            "<form#{attributes(base.merge(options))}><input#{token}>"
          end

          private

          def native(call)
            case call.name
            when :label then label(call)
            when :input then input(call)
            when :textarea then textarea(call)
            when :checkbox then checkbox(call)
            when :select then select(call)
            when :error then error(call)
            when :errors then errors(call)
            when :submit then submit(call)
            else raise Invalid, "f.#{call.name} is not a form helper"
            end
          end

          def label(call)
            field = field_of(call)
            "<label#{attributes({ 'for' => id_of(field) }.merge(call.options))}>#{text_of(call, 1)}</label>"
          end

          def input(call)
            field = field_of(call)
            "<input#{attributes(Attributes.new(field, @form).input.merge(call.options))}>"
          end

          def textarea(call)
            field = field_of(call)
            "<textarea#{attributes(Attributes.new(field, @form).textarea.merge(call.options))}></textarea>"
          end

          def checkbox(call)
            field = field_of(call)
            text = text_of(call, 1)
            "<label><input#{attributes(Attributes.new(field, @form).checkbox.merge(call.options))}> #{text}</label>"
          end

          def select(call)
            field = field_of(call)
            choices = Options.new(call.positional[1], call.options, view: @view)
            attrs = Attributes.new(field, @form).select.merge(call.options.except(*Options::KEYS))
            "<select#{attributes(attrs)}>#{choices.html}</select>"
          end

          def error(call)
            field = field_of(call)
            state = @form.field_error_state(field)
            base = { "id" => "#{id_of(field)}-error", "class" => "boto-field-error", "[hidden]" => "#{state}.nil?" }
            "<p#{attributes(base.merge(call.options))}><%= #{state} %></p>"
          end

          def errors(call)
            refuse_positional(call)
            state = @form.errors_state
            base = { "role" => "alert", "[hidden]" => "#{state}.empty?" }
            "<ul#{attributes(base.merge(call.options))}><% #{state}.each do |message| %>" \
              "<li><%= message %></li><% end %></ul>"
          end

          def submit(call)
            "<button#{attributes({ 'type' => 'submit' }.merge(call.options))}>#{text_of(call, 0)}</button>"
          end

          def component(call)
            call.name == :submit ? submit_component(call) : field_component(call)
          end

          # The field's control is the component's tag, with the props of its native element that it declares.
          def field_component(call)
            field = field_of(call)
            tag = Component.new(call.options["as"], registry: @registry)
            return wrapped_field(call, tag) if tag.wraps?

            raise Invalid, "f.checkbox with as: takes no text" if call.name == :checkbox && call.positional.size > 1

            native = Attributes.new(field, @form).public_send(call.name).merge(call.options.except("as"))
            props = tag.field(@form, field, native, options: select_options(call))
            "<#{tag.selector}#{attributes(props)}></#{tag.selector}>"
          end

          # The component takes the native element as its content, with none of its attributes on its own tag.
          def wrapped_field(call, tag)
            "<#{tag.selector}>#{native(call.without('as'))}</#{tag.selector}>"
          end

          def submit_component(call)
            tag = Component.new(call.options["as"], registry: @registry)
            tag.check_content!
            "<#{tag.selector}#{attributes(tag.props(call.options.except('as')))}>#{text_of(call, 0)}</#{tag.selector}>"
          end

          def select_options(call)
            return unless call.name == :select

            source = call.positional[1]
            raise Invalid, "f.select needs the options: a constant or a state" unless source.is_a?(Value::Reference)

            source
          end

          def field_of(call)
            name = call.positional.first
            raise Invalid, "f.#{call.name} needs the name of a field" unless name.is_a?(Symbol)

            @form.fields.find { it.name == name } or
              raise Invalid, "no field #{name.inspect} in form #{@form.name.inspect}"
          end

          def text_of(call, index)
            text = call.positional[index]
            raise Invalid, "f.#{call.name} needs a text" unless text.is_a?(String)

            CGI.escapeHTML(text)
          end

          def refuse_positional(call)
            raise Invalid, "f.#{call.name} takes no argument but its options" unless call.positional.empty?
          end

          def id_of(field) = Attributes.id_of(@form, field)

          def attributes(pairs) = pairs.map { |key, value| attribute(key, value) }.join

          def attribute(key, value)
            raise Invalid, "#{key} takes a literal, not a constant or a state" if value.is_a?(Value::Reference)

            case value
            when nil, false then ""
            when true then " #{key}"
            else %( #{key}="#{CGI.escapeHTML(value.to_s)}")
            end
          end
        end
      end
    end
  end
end
