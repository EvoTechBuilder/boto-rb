# frozen_string_literal: true

module Boto
  class Model
    # Checks the relationships passed to new. Like Check, it records every error instead of stopping at the first.
    module AssociationCheck
      REQUIRED_MESSAGE = "is required"

      module_function

      def loaded(association, attrs, errors)
        return Association::UNLOADED unless attrs.key?(association.name)

        value = attrs[association.name]
        message = violation(association, value)
        return value unless message

        errors << { field: association.name, message: }
        nil
      end

      # When the relationship is loaded, its id fills the foreign key, and a different key is an error.
      def foreign_key(definition, association, loaded, attrs, errors)
        return Check.field(definition, attrs, errors) unless loaded.is_a?(association.target)
        return Check.value(definition, loaded.id, errors) unless attrs.key?(definition.name)

        check_match(definition, association, loaded, attrs, errors)
        Check.field(definition, attrs, errors)
      end

      def check_match(definition, association, loaded, attrs, errors)
        return if attrs[definition.name] == loaded.id

        errors << { field: definition.name, message: "does not match #{association.name}" }
      end

      def violation(association, value)
        return collection_violation(association, value) if association.collection?
        return REQUIRED_MESSAGE if value.nil? && association.required
        return if value.nil? || association.target === value

        "must be a #{association.target.name}"
      end

      def collection_violation(association, value)
        return if value.is_a?(Array) && value.all? { association.target === _1 }

        "must be an Array of #{association.target.name}"
      end

      private_class_method :check_match, :violation, :collection_violation
    end
  end
end
