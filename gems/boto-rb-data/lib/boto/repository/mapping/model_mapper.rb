# frozen_string_literal: true

require "json"

module Boto
  class Repository
    module Mapping
      # Maps rows to a Boto::Model. The converters and the association table are built once, when the repository
      # declares its entity, so a row runs no reflection. Invalid rows name the repository and the id.
      class ModelMapper < Boto::Database::EntityMapper
        def initialize(model)
          @entity = model
          @types = ModelColumns.types(model).freeze
          @members = @types.keys.freeze
          @converters = build_converters
          @json_columns = @types.filter_map { |name, type| name if type == Boto::Json }.freeze
          @association_names = model.associations.map(&:name).freeze
        end

        def model? = true

        def build(row)
          attrs = row.slice(*@members, *@association_names)
          @converters.each { |name, convert| attrs[name] = convert.call(attrs[name]) if attrs.key?(name) }
          entity.new(**attrs)
        end

        # Json columns go to the database as text; everything else already reaches the driver as the model holds it.
        def row_for(record)
          row = record.to_h
          @json_columns.each { |name| row[name] = JSON.generate(row[name]) unless row[name].nil? }
          row
        end

        # Read from the entity on each call: the relationships are resolved (with their target) only at compile!.
        def association(name)
          entity.associations.find { _1.name == name } ||
            raise(ArgumentError, %(unknown association "#{name}" for #{entity}))
        end

        def schema_errors(table, schema)
          super + ModelSchema.new(entity, table, schema).errors
        end

        private

        def build_converters
          @types.filter_map do |name, type|
            convert = TypeConversion.for(type)
            [name, convert] if convert
          end.freeze
        end
      end
    end
  end
end
