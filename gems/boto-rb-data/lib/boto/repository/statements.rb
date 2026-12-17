# frozen_string_literal: true

module Boto
  class Repository
    # What a repository compiles at boot: the statements that never change (find, delete and count by id or table),
    # the decoders, and the caches for the statements whose shape depends on the call (writes and filtered selects).
    class Statements
      Statement = Boto::Orm::Statement
      Query = Boto::Orm::Query
      Order = Boto::Orm::Query::Order
      STAMPS = %i[created_at updated_at].freeze
      UPDATED_AT = %i[updated_at].freeze
      # Stands for the id in the by-id statements; the SQL keeps only the placeholder.
      ID_STAND_IN = 0

      attr_reader :table, :dialect, :mapper, :reader, :default_order, :insert_stamps, :update_stamps,
                  :find, :delete, :count, :wheres

      def initialize(name:, table:, dialect:, mapper:, columns:, id:)
        @table = table
        @dialect = dialect
        @mapper = mapper
        decoders = Mapping::ColumnDecoders.for(mapper.members, columns, dialect.name)
        @reader = RowReader.new(name: name, mapper: mapper, decoders: decoders)
        @primary_key = columns.select(&:primary_key).map(&:name).freeze
        @default_order = build_default_order(id)
        @upserts = ShapeCache.new
        @returning_upserts = ShapeCache.new
        @insert_stamps = stamps_in(mapper, STAMPS)
        @update_stamps = stamps_in(mapper, UPDATED_AT)
        @returning = dialect.returning? && id
        @inserts = ShapeCache.new
        @updates = ShapeCache.new
        @returning_updates = ShapeCache.new
        @bulk_inserts = ShapeCache.new
        @bulk_deletes = ShapeCache.new
        @update_froms = ShapeCache.new
        @db_types = columns.to_h { [it.name, it.db_type] }.freeze
        @wheres = ShapeCache.new
        @joiner = Joiner.new(mapper: mapper)
        compile_by_id(id)
        @count = Statement.new(sql: query.count_sql.first, arity: 0, kind: :select)
      end

      # A builder for the table, selecting every member in the order the reader expects.
      def query(executor = nil)
        builder = Query.new(table: table, dialect: dialect, column: mapper.method(:member), executor: executor,
                            joiner: @joiner)
        builder.select(*mapper.members)
      end

      def insert(names)
        @inserts.fetch(names) do
          sql = WriteSql.insert(dialect, table, names, returning: @returning)
          Statement.new(sql: sql, arity: names.size, kind: :insert)
        end
      end

      def update(names)
        @updates.fetch(names) do
          Statement.new(sql: WriteSql.update(dialect, table, names), arity: names.size + 1, kind: :execute)
        end
      end

      # PostgreSQL only: the UPDATE hands back the row, so the caller needs no find after it.
      def update_returning(names)
        @returning_updates.fetch(names) do
          sql = WriteSql.update(dialect, table, names, returning: mapper.members)
          Statement.new(sql: sql, arity: names.size + 1, kind: :select, decoders: reader.decoders)
        end
      end

      # A multi-row INSERT for row_count rows; its binds are the values of the rows, row after row.
      def bulk_insert(names, row_count)
        @bulk_inserts.fetch([names, row_count]) do
          sql = WriteSql.insert_rows(dialect, table, names, row_count)
          Statement.new(sql: sql, arity: names.size * row_count, kind: :execute)
        end
      end

      # PostgreSQL only: row_count rows of one shape in one UPDATE, binds: each row's id, then its values.
      def update_from(names, row_count)
        @update_froms.fetch([names, row_count]) do
          sql = WriteSql.update_from(dialect, table, names, @db_types, row_count)
          Statement.new(sql: sql, arity: (names.size + 1) * row_count, kind: :execute)
        end
      end

      # An upsert of row_count rows; its binds are the values of the rows, as in bulk_insert.
      def upsert(names, row_count, conflict, update)
        @upserts.fetch([names, row_count, conflict, update]) do
          sql = WriteSql.upsert(dialect, table, names, row_count, conflict: conflict, update: update)
          Statement.new(sql: sql, arity: names.size * row_count, kind: :execute)
        end
      end

      # PostgreSQL only: one row, read back by the statement itself (RETURNING the members of the entity).
      def upsert_returning(names, conflict, update)
        @returning_upserts.fetch([names, conflict, update]) do
          sql = WriteSql.upsert(dialect, table, names, 1, conflict: conflict, update: update, returning: mapper.members)
          Statement.new(sql: sql, arity: names.size, kind: :select, decoders: reader.decoders)
        end
      end

      # Read by the first upsert, not at prepare!: only the repositories that upsert pay for the index query.
      def unique_keys
        @unique_keys ||= UniqueKeys.new(yield, @primary_key)
      end

      def bulk_delete(id_count)
        @bulk_deletes.fetch(id_count) do
          Statement.new(sql: WriteSql.delete_ids(dialect, table, id_count), arity: id_count, kind: :execute)
        end
      end

      def returning? = @returning

      private

      # Without an id (a model with id false) there is nothing to find or delete by id.
      def compile_by_id(id)
        return unless id

        base = query
        by_id = base.where(base[:id] == ID_STAND_IN)
        @find = Statement.new(sql: by_id.to_sql.first, arity: 1, kind: :select, decoders: reader.decoders)
        @delete = Statement.new(sql: by_id.delete_sql.first, arity: 1, kind: :execute)
      end

      def build_default_order(id)
        names = id ? [:id] : @primary_key
        names.map { Order.new(column_name: it, direction_sql: Order::ASCENDING) }.freeze
      end

      def stamps_in(mapper, names) = names.select { mapper.index_of(it) }.freeze
    end
  end
end
