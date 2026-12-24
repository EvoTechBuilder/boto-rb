# frozen_string_literal: true

require "cgi/escape"

module Boto
  module Web
    module Compiler
      # The plain attributes of a component's tag that name a prop, as bindings: variant="ghost" becomes
      # [variant]="'ghost'". The value goes through the prop's type here, so a wrong one stops the boot with its line.
      module LiteralProps
        BARE = "true"

        module_function

        def bind(tag, component, path:)
          inputs = component.definition.inputs
          attributes = tag.attributes.map do |attr|
            input = attr.is_a?(Directives::Static) ? inputs[attr.name.to_sym] : nil
            input ? binding(attr, input, path:, line: tag.line) : attr
          end
          tag.with(attributes:)
        end

        # A bare attribute (disabled) is true, as in HTML.
        def binding(attr, input, path:, line:)
          text = attr.value == true ? BARE : CGI.unescapeHTML(attr.value)
          Directives::Directive.new(kind: :property, name: attr.name, modifiers: [],
                                    source: source(input.coerce(text), input), handler: nil)
        rescue Boto::Types::Invalid => e
          raise Error, "#{path}:#{line}: #{input.name}=#{text.inspect} #{e.message}"
        rescue Unsupported => e
          raise Error, "#{path}:#{line}: #{e.message}"
        end

        class Unsupported < StandardError; end

        # The value as the Ruby literal the expression compiler reads.
        def source(value, input)
          case value
          when String then "'#{value.gsub(/[\\']/) { "\\#{it}" }}'"
          when Integer, Float, true, false then value.to_s
          else raise Unsupported, "#{input.name} is not a text, a number or a boolean: write [#{input.name}]=\"...\""
          end
        end
      end
    end
  end
end
