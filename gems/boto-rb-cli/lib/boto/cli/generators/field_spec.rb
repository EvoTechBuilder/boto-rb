# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Parses "name:type" (a trailing "?" makes it optional) and renders the matching schema field line.
      # type is the FieldType; schema_reference is the schema file a non-scalar type points to, e.g.
      # "category_schema", or nil.
      class FieldSpec < Data.define(:name, :type, :type_source, :required, :schema_reference)
        IDENTIFIER = /\A[a-z][a-z0-9_]*\z/
        LIST = FieldType::LIST
        SCHEMA_SUFFIX = "schema"
        DEFAULT_HINT = "use name:type, e.g. price:float"
        DECIMAL_HINT = "decimal needs precision and scale, e.g. %s:decimal{10,2}"
        TYPES = {
          "string" => "String",
          "text" => "String",
          "integer" => "Integer",
          "bigint" => "Integer",
          "float" => "Float",
          "decimal" => "BigDecimal",
          "boolean" => "Boto::Boolean",
          "date" => "Date",
          "time" => "Time",
          "json" => "Boto::Json",
          "uuid" => "Boto::Uuid"
        }.freeze

        def self.parse(spec, namespace:)
          # The "?" is read from the whole spec, so it is stripped before splitting "name:type".
          parts = spec.delete_suffix("?").split(":", -1)
          raise invalid(spec) unless parts.size == 2

          name, text = parts
          raise invalid(spec) unless IDENTIFIER.match?(name)

          type = FieldType.parse(text)
          raise invalid(spec) unless type
          raise invalid(spec, format(DECIMAL_HINT, name)) if type.word == "decimal" && type.options.empty?

          new(name:, type:, type_source: type_source(type, namespace), required: !spec.end_with?("?"),
              schema_reference: schema_reference(type, namespace))
        end

        def self.type_source(type, namespace)
          return if type.references?

          element = TYPES.fetch(type.word) do
            ConstantName.new(type.word, namespace:).with_suffix(SCHEMA_SUFFIX).constant
          end
          type.list ? "[#{element}]" : element
        end

        def self.schema_reference(type, namespace)
          return if type.references? || TYPES.key?(type.word)

          ConstantName.new(type.word, namespace:).with_suffix(SCHEMA_SUFFIX).relative_path
        end

        def self.invalid(spec, hint = DEFAULT_HINT)
          Error.new(%(invalid field "#{spec}" (#{hint})))
        end

        private_class_method :type_source, :schema_reference, :invalid

        def references? = type.references?

        def declaration
          line = "field :#{name}, #{type_source}"
          required ? line : "#{line}, required: false"
        end

        def scalar? = TYPES.value?(type_source)
      end
    end
  end
end
