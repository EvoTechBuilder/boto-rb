# frozen_string_literal: true

module Boto
  class Repository
    module Mapping
      # The columns of a model as name => Ruby type, read before compile! so finders exist at boot. The id (when the
      # model has one) and the foreign keys map to nil, their type depends on the project's ids; compile! later fills
      # in the same names.
      module ModelColumns
        TIMESTAMP_TYPE = Time

        module_function

        def types(model)
          types = model.id? ? { id: nil } : {}
          model.field_definitions.each { types[it.name] = it.type }
          model.associations.each { types[it.key] = nil if it.belongs_to? }
          return types unless model.timestamps?

          types.merge(created_at: TIMESTAMP_TYPE, updated_at: TIMESTAMP_TYPE)
        end
      end
    end
  end
end
