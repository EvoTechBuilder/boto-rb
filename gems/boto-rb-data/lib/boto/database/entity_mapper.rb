# frozen_string_literal: true

module Boto
  module Database
    # Turns a row into an entity. A row is an Array in the order of members (the columns the statements select), so
    # no Hash is built per row. Data entities take the positional values; Boto::Model mappers add their own build.
    class EntityMapper
      attr_reader :entity, :members

      def initialize(entity, members = entity.members)
        @entity = entity
        @members = members.freeze
        @indexes = members.each_with_index.to_h.freeze
      end

      def build(row) = entity.new(*row)

      # Accepts a String or a Symbol, so filters and order fields can come from a request.
      def member(name)
        key = name.is_a?(String) ? name.to_sym : name
        return key if @indexes.key?(key)

        raise ArgumentError, %(unknown field "#{name}" for #{entity})
      end

      # The field type a model declares for a member; Data declares none.
      def type_of(_member) = nil

      # The position of a member in the row, nil when the entity does not declare it.
      def index_of(name) = @indexes[name]

      def missing_columns(columns)
        members - columns
      end

      def schema_errors(table, schema)
        missing_columns(schema.keys).map { %(column "#{it}" of #{entity} is missing in table #{table}) }
      end

      # Data has no relationships; Boto::Model mappers answer these.
      def model? = false

      def associations_for(names) = names.map { association(it) }

      def association(name)
        raise ArgumentError, %(unknown association "#{name}" for #{entity})
      end
    end
  end
end
