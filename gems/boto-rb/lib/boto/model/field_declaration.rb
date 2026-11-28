# frozen_string_literal: true

module Boto
  class Model
    # Validates one `field` declaration and freezes it into a Definition.
    class FieldDeclaration
      Definition = Data.define(:name, :type, :scalar, :required, :constraints, :precision, :scale, :text)

      NAME_FORMAT = /\A[a-z_][a-z0-9_]*\z/
      GENERATED_PREFIX = "__boto"
      # Names the model calls on its instances, which a field would replace. Public methods of Boto::Model are checked too.
      RESERVED_NAMES = %i[class freeze hash inspect to_h initialize with eql? deconstruct deconstruct_keys].freeze

      def self.build(name, type, required:, existing:, precision: nil, scale: nil, text: false, **constraints)
        symbol = validate_name!(name, existing)
        validate_type!(type)
        DatabaseOptions.validate!(type, precision:, scale:, text:)
        Definition.new(
          name: symbol, type:, scalar: Types.build(type, **constraints), required:,
          constraints: constraints.freeze, precision:, scale:, text:
        )
      end

      def self.validate_name!(name, existing)
        raise ArgumentError, "invalid field name #{name.inspect}" unless NAME_FORMAT.match?(name.to_s)

        symbol = name.to_sym
        raise ArgumentError, "reserved field name #{name}" if reserved?(symbol)
        raise ArgumentError, "duplicate field #{name}" if existing.any? { |definition| definition.name == symbol }

        symbol
      end

      def self.reserved?(symbol)
        RESERVED_NAMES.include?(symbol) || Boto::Model.public_method_defined?(symbol) || symbol.start_with?(GENERATED_PREFIX)
      end

      # Relationships and collections are not scalars, so they are declared with their own task.
      def self.validate_type!(type)
        return if Types::Scalar::DEFINITIONS.key?(type)

        raise ArgumentError, "unsupported model type #{type.inspect}"
      end

      private_class_method :validate_name!, :reserved?, :validate_type!
    end
  end
end
