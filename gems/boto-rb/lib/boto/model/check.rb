# frozen_string_literal: true

module Boto
  class Model
    # Runtime checks called by the generated initialize. Each records its errors, so one call reports them all.
    module Check
      REQUIRED_MESSAGE = "is required"
      UNKNOWN_MESSAGE = "is not a field"

      module_function

      def field(definition, attrs, errors)
        value = attrs[definition.name]
        message = violation(definition, value)
        return value unless message

        errors << { field: definition.name, message: }
        nil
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
      rescue Types::Invalid => error
        error.message
      end
    end
  end
end
