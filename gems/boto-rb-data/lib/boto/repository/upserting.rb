# frozen_string_literal: true

module Boto
  class Repository
    # Upserts: an INSERT whose conflict on the unique key becomes an UPDATE. The key is checked against the indexes
    # the database reports before any statement runs, so a wrong unique_by never reaches the database.
    module Upserting
      # Returns the entity as it is after the write.
      def upsert(attrs, unique_by:, update: nil)
        plan = upsert_plan([attrs], unique_by, update)
        return upsert_returning(plan) if statements.dialect.returning?

        binds = plan.values[0]
        translate_violations { statements.upsert(plan.names, 1, plan.conflict, plan.update).call(database, binds) }
        reread(plan)
      end

      # Returns the number of rows the statements wrote (inserted or updated).
      def upsert_many(rows, unique_by:, update: nil)
        return 0 if rows.empty?

        plan = upsert_plan(rows, unique_by, update)
        refuse_repeated_keys!(plan)
        run_batches(Batches.plan(plan.values, width: plan.names.size, max_binds: max_binds)) do |batch|
          statements.upsert(plan.names, batch.size, plan.conflict, plan.update).call(database, batch.flatten(1))
        end
      end

      private

      def upsert_plan(rows, unique_by, update)
        keys = Array(unique_by).map(&:to_sym)
        unique_keys.check!(keys, statements.table)
        symbolized_rows = rows.map { symbolized(it) }
        names, values = insert_values(symbolized_rows)
        UpsertPlan.build(names: names, values: values, sent: symbolized_rows.first.keys, keys: keys, update: update)
      end

      # PostgreSQL refuses a statement that touches a row twice and SQLite keeps the last row, so a repeated key is
      # refused here, the same on both.
      def refuse_repeated_keys!(plan)
        positions = plan.conflict.map { plan.names.index(it) }
        seen = {}
        plan.values.each_with_index do |row, index|
          key = row.values_at(*positions)
          raise ArgumentError, "upsert_many: row #{index} repeats the unique_by of row #{seen[key]}" if seen.key?(key)

          seen[key] = index
        end
      end

      # The unique indexes are read on the first upsert of this repository, not at prepare!.
      def unique_keys
        statements.unique_keys { database.schema.indexes(statements.table) }
      end

      def upsert_returning(plan)
        row = nil
        statement = statements.upsert_returning(plan.names, plan.conflict, plan.update)
        translate_violations { statement.each(database, plan.values[0]) { row = it } }
        row && reader.entity(row, nil)
      end

      # SQLite does not hand the row back, so it is read again by the key of the row just written.
      def reread(plan)
        values = plan.names.zip(plan.values[0]).to_h.slice(*plan.conflict)
        filtered(values).first
      end
    end
  end
end
