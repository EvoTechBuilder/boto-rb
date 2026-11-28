# frozen_string_literal: true

module Boto
  module Migration
    # create_table: the id, the block's columns and the timestamps. Rollback is drop_table.
    class CreateTable
      ID_TYPES = { integer: :integer, uuid: :uuid, uuid_v7: :uuid, uuid_v4: :uuid }.freeze

      attr_reader :table, :id_type

      def initialize(name, ids:, id: nil, timestamps: true, &block)
        @table = Identifier.check!(name)
        @id_type = ID_TYPES.fetch(id || ids) { raise ArgumentError, "id must be one of: #{ID_TYPES.keys.join(", ")}" }
        @timestamps = timestamps
        @block = block
      end

      def step
        Step.new(description: "create_table #{@table}", up: method(:create), down: ->(db) { db.drop_table(@table) })
      end

      private

      def create(db)
        table, id_type, timestamps, block = @table, @id_type, @timestamps, @block
        db.create_table(table) do
          TableWriter.new(self, db, table).build(id_type, timestamps, &block)
        end
      end
    end
  end
end
