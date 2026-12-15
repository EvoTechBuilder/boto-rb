# frozen_string_literal: true

module Boto
  class Repository
    module Mapping
      # The columns of a model as name => Ruby type, read before compile! so finders exist at boot. The id (when the
      # model has one) and the foreign keys map to nil, their type depends on the project's ids; compile! later fills
      # in the same names.
      module ModelColumns
        module_function

        def types(model)
          types = model.id? ? { id: nil } : {}
          model.field_definitions.each { types[it.name] = it.type }
          model.associations.each { types[it.key] = nil if it.belongs_to? }
          return types unless model.timestamps?

          timestamp = Boto::Model::ImplicitFields.timestamp_type
          types.merge(created_at: timestamp, updated_at: timestamp)
        end
      end
    end
  end
end
