# frozen_string_literal: true

require "json"

module Boto
  class Repository
    module Mapping
      # Maps rows to a Boto::Model. The converters and the association table are built once, when the repository
      # declares its entity, so a row runs no reflection. The row is an Array in the order of members.
      class ModelMapper < Boto::Database::EntityMapper
        def initialize(model)
          @types = ModelColumns.types(model).freeze
          super(model, @types.keys)
          @converters = @members.map { TypeConversion.for(@types[it]) }.freeze
          @json_columns = @types.filter_map { |name, type| name if type == Boto::Json }.freeze
          @attachment_columns = @types.filter_map { |name, type| name if type == Boto::Attachment }.freeze
        end

        def model? = true

        # relations: the loaded associations (name => model), which the model takes in its constructor.
        def build(row, relations = nil)
          attrs = {}
          @members.each_index { |index| attrs[@members[index]] = convert(index, row[index]) }
          attrs.merge!(relations) if relations
          entity.new(**attrs)
        end

        # Json and attachment columns go to the database as JSON text; everything else already reaches the driver as
        # the model holds it.
        def row_for(record)
          row = record.to_h
          @json_columns.each { |name| row[name] = JSON.generate(row[name]) unless row[name].nil? }
          @attachment_columns.each { |name| row[name] = JSON.generate(row[name].to_h) unless row[name].nil? }
          row
        end

        # Read from the entity on each call: the relationships are resolved (with their target) only at compile!.
        def association(name)
          entity.associations.find { it.name == name } ||
            raise(ArgumentError, %(unknown association "#{name}" for #{entity}))
        end

        def schema_errors(table, schema)
          super + ModelSchema.new(entity, table, schema).errors
        end

        private

        def convert(index, value)
          convert = @converters[index]
          convert ? convert.call(value) : value
        end
      end
    end
  end
end
