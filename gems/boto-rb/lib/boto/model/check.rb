# frozen_string_literal: true

module Boto
  class Model
    # Runtime checks called by the generated initialize. Each records its errors, so one call reports them all.
    module Check
      REQUIRED_MESSAGE = "is required"
      UNKNOWN_MESSAGE = "is not a field"

      # A LocalTime is stored in the zone in use; every other type is stored as it came.
      STORED = { Boto::LocalTime => ->(value) { value && Boto::TimeZone.current.at(value) } }.freeze

      module_function

      def field(definition, attrs, errors)
        value(definition, attrs[definition.name], errors)
      end

      # Checks a value as given, so a foreign key taken from a loaded relationship is checked the same way.
      def value(definition, input, errors)
        message = violation(definition, input)
        return stored(definition.type, input) unless message

        errors << { field: definition.name, message: }
        nil
      end

      def stored(type, value)
        conversion = STORED[type]
        conversion ? conversion.call(value) : value
      end

      def unknown_keys(attrs, names, errors)
        attrs.each_key do |key|
          errors << { field: key, message: UNKNOWN_MESSAGE } unless names.include?(key)
        end
      end

      def violation(definition, value)
        return REQUIRED_MESSAGE if value.nil? && definition.required
        return if value.nil?
        return Strictness::MESSAGES.fetch(definition.type) unless Strictness.accepts?(definition.type, value)

        definition.scalar.coerce(value)
        nil
      rescue Types::Invalid => e
        e.message
      end
    end
  end
end
