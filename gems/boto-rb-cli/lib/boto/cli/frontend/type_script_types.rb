# frozen_string_literal: true

require "json"

module Boto
  module CLI
    module Frontend
      # Turns the component schemas of a Boto OpenAPI document into TypeScript interfaces (proposta 0040).
      class TypeScriptTypes
        REF_PREFIX = "#/components/schemas/"
        BINARY_FORMAT = "binary"
        BLOB = "Blob"
        UNKNOWN = "unknown"
        NEVER = "never"
        EMPTY_OBJECT = "{}"
        SCALAR_TYPES = {
          "integer" => "number", "number" => "number", "string" => "string", "boolean" => "boolean"
        }.freeze
        INVALID_IDENTIFIER_CHARS = /[^A-Za-z0-9_$]/
        LEADING_DIGIT = /\A(?=\d)/
        PLAIN_PROPERTY = /\A[A-Za-z_$][A-Za-z0-9_$]*\z/
        # A type with a space ("{ a: string }", "\"a\" | \"b\"") needs Array<T>, because T[] would not parse.
        COMPOUND_SEPARATOR = " "

        def initialize(document)
          @schemas = document.fetch("components", {}).fetch("schemas", {})
        end

        # Interfaces come in alphabetical order of the schema name, separated by a blank line.
        def source
          entries = @schemas.sort_by(&:first).map { |name, schema| [identifier(name), schema] }
          names = entries.map(&:first)
          raise ArgumentError, "two schemas map to the same TypeScript name" unless names.uniq.size == names.size

          entries.map { |name, schema| "#{declaration(name, schema)}\n" }.join("\n")
        end

        private

        def declaration(name, schema)
          return "export type #{name} = #{expression(schema)};" unless schema.key?("properties")

          lines = members(schema).map { |member| "  #{member};" }
          return "export interface #{name} #{EMPTY_OBJECT}" if lines.empty?

          ["export interface #{name} {", *lines, "}"].join("\n")
        end

        # Properties keep the order of the document (the declaration order of the schema).
        def members(schema)
          required = schema.fetch("required", [])
          schema.fetch("properties", {}).map do |key, value|
            "#{property_name(key)}#{'?' unless required.include?(key)}: #{expression(value)}"
          end
        end

        def expression(schema)
          return identifier(schema["$ref"].delete_prefix(REF_PREFIX)) if schema.key?("$ref")
          return enum_union(schema["enum"]) if schema.key?("enum")
          return BLOB if schema["format"] == BINARY_FORMAT

          type_expression(schema)
        end

        # A type array (Json: ["object", "array"]) and a schema without type have no single TypeScript shape.
        def type_expression(schema)
          type = schema["type"]
          return UNKNOWN unless type.is_a?(String)
          return array_expression(schema) if type == "array"
          return inline_object(schema) if type == "object"

          SCALAR_TYPES.fetch(type, UNKNOWN)
        end

        def array_expression(schema)
          item = schema.key?("items") ? expression(schema["items"]) : UNKNOWN
          item.include?(COMPOUND_SEPARATOR) ? "Array<#{item}>" : "#{item}[]"
        end

        def inline_object(schema)
          fields = members(schema)
          fields.empty? ? EMPTY_OBJECT : "{ #{fields.join('; ')} }"
        end

        def enum_union(values)
          return NEVER if values.empty?

          values.map { |value| JSON.generate(value) }.join(" | ")
        end

        def identifier(name)
          name.gsub(INVALID_IDENTIFIER_CHARS, "_").sub(LEADING_DIGIT, "_")
        end

        def property_name(key)
          PLAIN_PROPERTY.match?(key) ? key : JSON.generate(key)
        end

        # TypeScriptClient and TypeScriptOperation reuse these for params, bodies, responses and event names.
        public :expression, :identifier, :property_name
      end
    end
  end
end
