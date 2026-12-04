# frozen_string_literal: true

module Boto
  # Shared param types: coercion, restrictions, serialization and JSON Schema.
  module Types
    PATH_SEPARATOR = "."
    INDEX_OPEN = "["

    TYPES_ONLY_FOR_FILES_MESSAGE = "types: is only supported for Boto::FormFile"

    # DecimalDigits rejects precision/scale on any type but BigDecimal, so File, List and SchemaRef never get them.
    def self.build(type, min: nil, max: nil, enum: nil, pattern: nil, types: nil, precision: nil, scale: nil)
      digits = DecimalDigits.build(type, precision:, scale:)
      return File.build(min:, max:, enum:, pattern:, types:) if type == Boto::FormFile
      return List.build(type, min:, max:, enum:, pattern:, types:) if type.is_a?(Array)

      raise ArgumentError, TYPES_ONLY_FOR_FILES_MESSAGE unless types.nil?

      build_scalar_or_ref(type, min:, max:, enum:, pattern:, digits:)
    end

    def self.build_scalar_or_ref(type, min:, max:, enum:, pattern:, digits: nil)
      definition = Scalar::DEFINITIONS[type]
      return Scalar.build(definition, min:, max:, enum:, pattern:, digits:) if definition
      return SchemaRef.build(type, min:, max:, enum:, pattern:) if SchemaRef.schema?(type)

      raise ArgumentError, "unsupported type #{type.inspect}"
    end

    def self.join_path(prefix, path)
      return prefix if path.empty?
      return path if prefix.empty?

      path.start_with?(INDEX_OPEN) ? "#{prefix}#{path}" : "#{prefix}#{PATH_SEPARATOR}#{path}"
    end

    def self.reject_options!(kind, **options)
      options.each do |name, value|
        raise ArgumentError, "#{name} is not supported for #{kind}" unless value.nil?
      end
    end
  end
end
