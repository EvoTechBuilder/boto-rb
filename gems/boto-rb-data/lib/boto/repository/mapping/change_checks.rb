# frozen_string_literal: true

module Boto
  class Repository
    module Mapping
      # Checks only the fields an update names, with the rules of the model's new (Check, AssociationCheck), before
      # any statement runs. The definitions are read once, when the mapper is built.
      class ChangeChecks
        def initialize(model)
          @input_names = model.input_names
          @definitions = model.field_definitions.to_h { [it.name, it] }
          @associations = model.associations.to_h { [it.name, it] }
        end

        # The columns to write (name => checked value), or Invalid with every error of the names given.
        def call(values)
          errors = []
          Boto::Model::Check.unknown_keys(values, @input_names, errors)
          columns = {}
          values.each { |name, input| add(columns, name, input, values, errors) if @input_names.include?(name) }
          raise Boto::Model::Invalid, errors unless errors.empty?

          columns
        end

        private

        def add(columns, name, input, values, errors)
          association = @associations[name]
          return add_association(columns, association, values, errors) if association

          columns[name] = Boto::Model::Check.value(@definitions.fetch(name), input, errors)
        end

        # A loaded belongs_to fills its foreign key with the id; a has_many has no column and is only checked.
        def add_association(columns, association, values, errors)
          loaded = Boto::Model::AssociationCheck.loaded(association, values, errors)
          return unless association.belongs_to? && loaded.is_a?(association.target)

          key = association.key
          check_match(association, values, loaded.id, errors) if values.key?(key)
          columns[key] = Boto::Model::Check.value(@definitions.fetch(key), loaded.id, errors)
        end

        # A foreign key given next to its relationship must name the same row, as in new.
        def check_match(association, values, id, errors)
          return if values[association.key] == id

          errors << { field: association.key, message: "does not match #{association.name}" }
        end
      end
    end
  end
end
