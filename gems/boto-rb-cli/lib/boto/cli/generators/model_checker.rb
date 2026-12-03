# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Refuses the model fields that cannot be declared: lists and schemas are not model types,
      # and a reference needs the model it points at, because that model gives the foreign key's table.
      class ModelChecker
        def initialize(folder)
          @folder = folder
        end

        def check!(fields) = fields.each { check_field!(_1) }

        private

        def check_field!(field)
          return check_target!(field) if field.references?
          return if field.scalar?

          raise Error, %(model field "#{field.name}" must be a scalar type or references)
        end

        def check_target!(field)
          return if @folder.model?(field.name)

          raise Error, %(unknown model "#{field.name}" for #{field.name}:references (generate #{field.name} first))
        end
      end
    end
  end
end
