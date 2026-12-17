# frozen_string_literal: true

require "json"

module Boto
  class Repository
    module Mapping
      # Maps rows to a Boto::Model. The converters, the checks and the association table are built once, when the
      # repository is prepared, so a row runs no reflection. The row is an Array in the order of members, which is the
      # order of the model's fields, so the model takes it as it is.
      class ModelMapper < Boto::Database::EntityMapper
        # trusted: the fields the database guarantees (ReadChecks), which a row does not check again.
        def initialize(model, trusted = [])
          @types = ModelColumns.types(model).freeze
          super(model, @types.keys)
          @conversions = conversions_for(trusted).freeze
          @checked = checks_for(model, trusted).freeze
          @changes = ChangeChecks.new(model)
          @json_columns = @types.filter_map { |name, type| name if type == Boto::Json }.freeze
          @attachment_columns = @types.filter_map { |name, type| name if type == Boto::Attachment }.freeze
        end

        def model? = true

        def type_of(member) = @types[member]

        # relations: the loaded associations (name => model), which the model takes with its values. A row with no
        # conversion and no check goes to restore as it is; otherwise it is copied only if one of them changes a value,
        # since the driver's row is frozen.
        def build(row, relations = nil)
          values = @conversions.empty? && @checked.empty? ? row : converted(row)
          entity.restore(values, relations)
        end

        # Json and attachment columns go to the database as JSON text; everything else already reaches the driver as
        # the model holds it.
        def row_for(record) = encode(record.to_h)

        # The checked columns of an update: only the names given, with the same rules as new.
        def changes(values) = encode(@changes.call(values))

        def encode(row)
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

        def conversions_for(trusted)
          @members.each_index.filter_map do |index|
            member = @members[index]
            convert = TypeConversion.for(@types[member], checked: !trusted.include?(member))
            [index, convert] if convert
          end
        end

        # Only the fields the database does not guarantee, with their definitions: Check.value checks one at a time.
        def checks_for(model, trusted)
          definitions = model.field_definitions.to_h { [it.name, it] }
          @members.each_index.filter_map do |index|
            member = @members[index]
            [index, definitions[member]] if definitions[member] && !trusted.include?(member)
          end
        end

        # The driver's row is frozen and most converters hand the same object back (PostgreSQL already returns a
        # Time for a timestamp), so the row is copied only when a value really changes.
        def converted(row)
          values = row
          @conversions.each { |index, convert| values = replaced(values, row, index, convert.call(values[index])) }
          @checked.empty? ? values : check(values, row)
        end

        # Same error as the new of the model: every failing field is listed, and the Invalid names them all.
        # The errors Array is made only for an invalid row: a valid read allocates nothing here.
        def check(values, row)
          errors = nil
          @checked.each do |index, definition|
            value = values[index]
            message = Boto::Model::Check.violation(definition, value)
            next (errors ||= []) << { field: definition.name, message: } if message

            values = replaced(values, row, index, Boto::Model::Check.stored(definition.type, value))
          end
          raise Boto::Model::Invalid, errors if errors

          values
        end

        def replaced(values, row, index, value)
          return values if value.equal?(values[index])

          values = values.dup if values.equal?(row)
          values[index] = value
          values
        end
      end
    end
  end
end
