# frozen_string_literal: true

module Boto
  module Migration
    module Dsl
      # create_table: the id, the block's columns and the timestamps. Rollback is drop_table.
      class CreateTable
        ID_TYPES = { integer: :integer, bigint: :bigint, uuid: :uuid, uuid_v7: :uuid, uuid_v4: :uuid }.freeze

        # id_type is nil for a table without id (id: false).
        attr_reader :table, :id_type

        def initialize(name, ids:, id: nil, timestamps: true, &block)
          @table = Identifier.check!(name)
          @id_type = id_type_for(id, ids)
          @timestamps = timestamps
          @block = block
        end

        def step
          Plan::Step.new(description: "create_table #{@table}", up: method(:create),
                         down: ->(pool) { pool.ddl.drop_table(@table) })
        end

        private

        # false is the table without id; nil falls back to the project's ids.
        def id_type_for(id, ids)
          return if id == false

          ID_TYPES.fetch(id || ids) { raise ArgumentError, "id must be one of: #{ID_TYPES.keys.join(', ')}, or false" }
        end

        def create(pool)
          table = @table
          id_type = @id_type
          timestamps = @timestamps
          block = @block
          pool.ddl.create_table(table) do
            Recorders::TableWriter.new(self, pool, table).build(id_type, timestamps, &block)
          end
        end
      end
    end
  end
end
