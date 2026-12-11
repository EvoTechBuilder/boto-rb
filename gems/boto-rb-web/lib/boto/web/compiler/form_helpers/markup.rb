# frozen_string_literal: true

require "cgi"

module Boto
  module Web
    module Compiler
      class FormHelpers
        # The HTML of each helper of one form. The defaults come first and the call's options override them.
        class Markup
          # shortcut: textarea, select and checkbox come with the field attributes (tasks 8 and 9 of the plan).
          UNSUPPORTED = %i[textarea select checkbox].freeze

          def initialize(form)
            @form = form
          end

          def helper(call)
            case call.name
            when :label then label(call)
            when :input then input(call)
            when :error then error(call)
            when :errors then errors(call)
            when :submit then submit(call)
            when *UNSUPPORTED then raise Invalid, "f.#{call.name} is not supported yet (proposal 0069)"
            else raise Invalid, "f.#{call.name} is not a form helper"
            end
          end

          # The browser sends the form through its action; without JavaScript there is no POST to the endpoint yet.
          def form_open(action, options)
            base = { "method" => "post", "(submit.prevent)" => action.to_s }
            token = attributes("type" => "hidden", "name" => "authenticity_token", "[attr.value]" => "csrf_token")
            "<form#{attributes(base.merge(options))}><input#{token}>"
          end

          private

          def label(call)
            field = field_of(call)
            "<label#{attributes({ "for" => id_of(field) }.merge(call.options))}>#{text_of(call, 1)}</label>"
          end

          def input(call)
            field = field_of(call)
            name = field.name.to_s
            base = { "name" => name, "id" => id_of(field), "[(model)]" => name }
            "<input#{attributes(base.merge(call.options))}>"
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
            "<button#{attributes({ "type" => "submit" }.merge(call.options))}>#{text_of(call, 0)}</button>"
          end

          def field_of(call)
            name = call.positional.first
            raise Invalid, "f.#{call.name} needs the name of a field" unless name.is_a?(Symbol)

            @form.fields.find { _1.name == name } or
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

          def id_of(field) = "#{@form.name}_#{field.name}"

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
