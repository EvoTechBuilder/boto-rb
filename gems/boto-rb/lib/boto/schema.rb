# frozen_string_literal: true

module Boto
  # A typed shape for input (coerce) and output (serialize). Subclasses declare fields;
  # compile! generates the per-request methods once, so a request runs direct accessors only.
  class Schema
    class OutputError < StandardError; end

    FIELD_NAME = /\A[a-z_][a-z0-9_]*\z/
    # Methods the schema calls on its instances; a field with one of these names would replace them.
    RESERVED_NAMES = %i[class freeze hash inspect to_h initialize].freeze
    # Prefix of the methods the Compiler generates; a field with it would collide with them.
    GENERATED_PREFIX = "__boto"
    MUST_BE_OBJECT = "must be an object"
    REQUIRED_MESSAGE = "is required"
    REF_PREFIX = "#/components/schemas/"
    NAMESPACE_SEPARATOR = "::"
    FORM_FILE_NESTED_MESSAGE = "%s: Boto::FormFile is only supported in top-level fields of a body schema"
    ATTACHMENT_NOT_A_SCHEMA_TYPE = "Boto::Attachment is not a schema type: return the URL (storage.url) in a String field"

    Field = Data.define(:name, :key, :type, :required, :declared_type)

    def self.field(name, type, required: true, **constraints)
      raise FrozenError, "#{self} is already compiled" if compiled?
      raise ArgumentError, ATTACHMENT_NOT_A_SCHEMA_TYPE if attachment_type?(type)

      name = validate_field_name!(name)
      definition = Field.new(
        name:, key: name.to_s.freeze, type: Types.build(type, **constraints),
        required:, declared_type: type
      )
      fields << definition
      attr_reader name

      name
    end

    def self.fields
      @fields ||= []
    end

    def self.compiled?
      @compiled == true
    end

    def self.compile!
      # @compiling guards schemas that reference each other (A -> B -> A).
      return self if compiled? || @compiling

      guarded_compile
      self
    end

    # ensure resets the flag so a failed compile can be retried; fields freeze only once the code exists.
    def self.guarded_compile
      @compiling = true
      nested_schemas.each(&:compile!)
      Compiler.new(self).compile
      fields.freeze
      @compiled = true
    ensure
      @compiling = false
    end

    # Before compile! these call compile!, which defines the generated versions that replace them.
    def self.coerce(input) = compile!.coerce(input)

    def self.serialize(object) = compile!.serialize(object)

    # Memoized only once compiled, when the fields can no longer change.
    def self.json_schema
      return build_json_schema.freeze unless compiled?

      @json_schema ||= build_json_schema.freeze
    end

    def self.json_schema_ref
      @json_schema_ref ||= { "$ref" => "#{REF_PREFIX}#{schema_name}" }.freeze
    end

    # Drops the first namespace segment: Orders::Admin::UserSchema -> AdminUserSchema.
    def self.schema_name
      segments = name.to_s.split(NAMESPACE_SEPARATOR)
      segments.size > 1 ? segments.drop(1).join : name.to_s
    end

    def self.build_json_schema
      schema = { "type" => "object", "properties" => json_properties }
      required = fields.select(&:required).map(&:key)
      schema["required"] = required.freeze unless required.empty?
      schema
    end

    def self.json_properties
      fields.to_h { |field| [field.key, field.type.json_schema] }.freeze
    end

    # Schemas referenced by fields; public so a schema can walk the ones it reaches.
    def self.nested_schemas
      fields.flat_map { |field| schemas_in(field.declared_type) }.uniq
    end

    def self.schemas_in(type)
      case type
      when Array then type.flat_map { |item| schemas_in(item) }
      when Class then Types::SchemaRef.schema?(type) ? [type] : []
      else []
      end
    end

    # Each entry is [key, declared types, list?]; a multipart body is a flat form, so files live only at the top level.
    def self.form_file_fields
      return build_form_file_fields.freeze unless compiled?

      @form_file_fields ||= build_form_file_fields.freeze
    end

    def self.form_file?
      form_file_fields.any?
    end

    def self.build_form_file_fields
      reject_nested_form_files!
      fields.filter_map { |field| form_file_entry(field) }
    end

    def self.form_file_entry(field)
      return unless file_in?(field.type)

      list = field.type.is_a?(Types::List)
      file = list ? field.type.item : field.type
      raise ArgumentError, format(FORM_FILE_NESTED_MESSAGE, schema_name) unless file.is_a?(Types::File)

      [field.key, file.types, list].freeze
    end

    def self.file_in?(type)
      case type
      when Types::File then true
      when Types::List then file_in?(type.item)
      else false
      end
    end

    # Walks every schema reachable from this one; visited guards cycles (A -> B -> A).
    def self.reject_nested_form_files!
      pending = nested_schemas
      visited = []
      until pending.empty?
        schema = pending.pop
        next if visited.include?(schema) || !(schema <= Boto::Schema)

        visited << schema
        raise ArgumentError, format(FORM_FILE_NESTED_MESSAGE, schema_name) if schema.fields.any? do |field|
          file_in?(field.type)
        end

        pending.concat(schema.nested_schemas)
      end
    end

    # A list of attachments is refused too, so the item type cannot sneak past the check.
    def self.attachment_type?(type)
      type == Boto::Attachment || (type.is_a?(Array) && type.first == Boto::Attachment)
    end

    def self.validate_field_name!(name)
      raise ArgumentError, "invalid field name #{name.inspect}" unless FIELD_NAME.match?(name.to_s)

      symbol = name.to_sym
      raise ArgumentError, "reserved field name #{name}" if reserved_name?(symbol)
      raise ArgumentError, "duplicate field #{name}" if fields.any? { |field| field.name == symbol }

      symbol
    end

    # Ruby keywords stay allowed: `object.end` is valid Ruby and they are common JSON keys.
    def self.reserved_name?(symbol)
      RESERVED_NAMES.include?(symbol) ||
        Boto::Schema.public_method_defined?(symbol) ||
        symbol.start_with?(GENERATED_PREFIX)
    end

    # Helpers below are private class methods; the generated code calls them with an implicit receiver.
    def self.__boto_require_object(input)
      raise Types::Invalid.single(MUST_BE_OBJECT) unless input.is_a?(Hash)
    end

    def self.__boto_coerce_field(field, input)
      raw = __boto_read_input(input, field)
      return field.type.coerce(raw) unless raw.nil?
      raise Types::Invalid.single(REQUIRED_MESSAGE) if field.required

      nil
    end

    def self.__boto_add_errors(errors, field, invalid)
      errors ||= []
      errors.concat(invalid.errors.map { |error| error.merge(path: Types.join_path(field.key, error[:path])) })
    end

    def self.__boto_dump(field, value)
      return field.type.dump(value) unless value.nil?
      raise OutputError, "#{schema_name}.#{field.name} is required" if field.required

      nil
    end

    def self.__boto_read_input(hash, field)
      hash.key?(field.key) ? hash[field.key] : hash[field.name]
    end

    def self.__boto_read_output(hash, field)
      hash.key?(field.name) ? hash[field.name] : hash[field.key]
    end

    private_class_method :validate_field_name!, :reserved_name?, :guarded_compile,
                         :build_json_schema, :json_properties,
                         :schemas_in,
                         :build_form_file_fields, :form_file_entry, :file_in?, :reject_nested_form_files!,
                         :__boto_require_object, :__boto_coerce_field, :__boto_add_errors,
                         :__boto_dump, :__boto_read_input, :__boto_read_output

    def ==(other)
      other.class == self.class && other.to_h == to_h
    end
    alias eql? ==

    def hash
      [self.class, to_h].hash
    end

    def inspect
      "#<#{self.class.schema_name} #{inspect_pairs}>"
    end

    private

    def inspect_pairs
      to_h.map { |key, value| "#{key}=#{value.inspect}" }.join(" ")
    end

    def __boto_plain(value)
      case value
      when Schema then value.to_h
      when Array then value.map { |item| __boto_plain(item) }
      else value
      end
    end
  end
end
