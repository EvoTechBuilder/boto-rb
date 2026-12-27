# frozen_string_literal: true

require "cgi"

module Boto
  module Web
    module Compiler
      class FormHelpers
        # The <option>s of a select: a constant read at boot (a Hash, pairs or plain values), or a state of the view
        # that the browser loops over. The prompt, when given, is the first option and has no value. A Hash as the
        # label of an entry makes an <optgroup> of its own pairs, one level deep.
        class Options
          # The select's own options; the rest of the call's options are attributes of the <select>.
          KEYS = %w[prompt value label].freeze
          FIELD_NAME = /\A\w+\z/

          def initialize(source, options, view:)
            raise Invalid, "f.select needs the options: a constant or a state" unless source.is_a?(Value::Reference)

            @source = source
            @options = options
            @view = view
          end

          def html = prompt + (@source.kind == :state ? state_items : constant_items)

          private

          def prompt
            text = @options["prompt"]
            return "" if text.nil?
            raise Invalid, "prompt: takes a text" unless text.is_a?(String)

            %(<option value="">#{CGI.escapeHTML(text)}</option>)
          end

          def constant_items = pairs(constant_value).map { |value, label| item(value, label) }.join

          def pairs(value)
            case value
            when Hash then value.to_a
            when Array then value.map { |item| item.is_a?(Array) ? item : [item, item] }
            else raise Invalid, "#{@source.name} is not a Hash or an Array"
            end
          end

          # The constant as the view's namespace sees it: the innermost scope first, then the top level.
          def constant_value
            scopes.each do |scope|
              path = [scope, @source.name].reject(&:empty?).join("::")
              return Object.const_get(path) if Object.const_defined?(path)
            end
            raise Invalid, "#{@source.name} is not a constant"
          end

          def scopes
            parts = @view.name.to_s.split("::")
            parts.size.downto(0).map { parts.first(it).join("::") }
          end

          # The field names go into the template's source, so they are checked before they get there.
          def state_items
            value = field_name(:value)
            label = field_name(:label)
            "<% #{@source.name}.each do |item| %>" \
              "<option [attr.value]=\"item.#{value}\"><%= item.#{label} %></option><% end %>"
          end

          def field_name(key)
            name = @options.fetch(key.to_s) { raise Invalid, "a select of a state needs #{key}: the name of a field" }
            raise Invalid, "#{key}: takes the name of a field" unless name.is_a?(Symbol) && FIELD_NAME.match?(name.to_s)

            name
          end

          def item(value, label)
            label.is_a?(Hash) ? group(value, label) : option(value, label)
          end

          def group(label, entries)
            raise Invalid, "an optgroup takes one level of options" if entries.any? { |_, text| text.is_a?(Hash) }

            inner = entries.map { |value, text| option(value, text) }.join
            %(<optgroup label="#{CGI.escapeHTML(label.to_s)}">#{inner}</optgroup>)
          end

          def option(value, label)
            %(<option value="#{CGI.escapeHTML(value.to_s)}">#{CGI.escapeHTML(label.to_s)}</option>)
          end
        end
      end
    end
  end
end
