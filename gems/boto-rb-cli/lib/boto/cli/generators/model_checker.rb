# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Refuses the model fields that cannot be declared, and finds the project whose model each reference points at:
      # this project first, then its refs in Botofile order. A name in two refs needs the explicit catalog/product form.
      class ModelChecker
        SCALAR_MESSAGE = %(model field "%s" must be a scalar type or references)
        UNKNOWN_MESSAGE = %(unknown model "%{label}" for %{label}:references (generate %{name} first))
        AMBIGUOUS_MESSAGE = "%{name} is in %{owners}; write %{first}/%{name}:references"

        # folders: the ProjectFolder of each project that may hold the model, this project first, then its refs.
        def initialize(folders)
          @folders = folders
        end

        # Returns the fields; a reference carries the owner of its model, nil when the model is this project's.
        def check!(fields) = fields.map { check_field!(_1) }

        private

        def own = @folders.keys.first

        def check_field!(field)
          return resolve(field) if field.references?
          return field if field.storable?

          raise Error, format(SCALAR_MESSAGE, field.name)
        end

        def resolve(field)
          owner = field.owner ? explicit_owner(field) : search(field)
          field.with(owner: (owner unless owner == own))
        end

        # `catalog/product:references`: the project must be this one or a ref, and hold the model.
        def explicit_owner(field)
          folder = @folders.fetch(field.owner) do
            raise Error, format(BlueprintBuilder::NOT_REFERENCED_MESSAGE, project: field.owner, owner: own)
          end
          raise Error, unknown_message(field) unless folder.model?(field.name)

          field.owner
        end

        def search(field)
          found = @folders.keys.select { @folders.fetch(_1).model?(field.name) }
          raise Error, unknown_message(field) if found.empty?
          return found.first if found.first == own || found.size == 1

          raise Error, format(AMBIGUOUS_MESSAGE, name: field.name, owners: found.join(" and "), first: found.first)
        end

        def unknown_message(field)
          label = field.owner ? "#{field.owner}/#{field.name}" : field.name
          format(UNKNOWN_MESSAGE, label: label, name: field.name)
        end
      end
    end
  end
end
