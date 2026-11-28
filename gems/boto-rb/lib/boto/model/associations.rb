# frozen_string_literal: true

module Boto
  class Model
    # Works on all the relationships of one model at compile time.
    module Associations
      module_function

      def resolve(owner, declared)
        declared.map { _1.resolve(owner) }.freeze
      end

      # Each belongs_to gets a column typed by the project's ids, the same type as the ids of its target.
      def foreign_key_definitions(associations, ids:, existing:)
        type = ImplicitFields.id_type(ids)
        associations.select(&:belongs_to?).map do |association|
          FieldDeclaration.build(association.key, type, required: association.required, existing:)
        end
      end

      def check_names!(associations, field_names)
        clash = associations.find { field_names.include?(_1.name) }
        return unless clash

        raise ArgumentError, "#{clash.name} is both a field and an association"
      end

      # The start of a copy made by with. A relationship the changes replace, or whose key they change, is
      # dropped with its key, so the copy takes the key from the new relationship or the new key.
      def copy_values(model, changes)
        dropped = model.class.associations.select { changes.key?(_1.name) || changes.key?(_1.key) }
        fields = model.to_h.except(*dropped.map(&:key))
        loaded = model.association_values.reject do |name, value|
          value.equal?(Association::UNLOADED) || dropped.any? { _1.name == name }
        end
        fields.merge(loaded)
      end
    end
  end
end
