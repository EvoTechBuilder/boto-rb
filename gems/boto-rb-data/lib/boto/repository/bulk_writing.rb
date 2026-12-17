# frozen_string_literal: true

module Boto
  class Repository
    # Bulk writes: one statement per batch, and one transaction around the batches when there are several, so a
    # failure undoes all of them. The rows are checked as create checks them, before any statement runs.
    module BulkWriting
      # Returns the number of rows written.
      def insert_many(rows)
        return 0 if rows.empty?

        names, value_rows = insert_values(rows.map { symbolized(it) })
        run_batches(Batches.plan(value_rows, width: names.size, max_binds: max_binds)) do |batch|
          statements.bulk_insert(names, batch.size).call(database, batch.flatten(1))
        end
      end

      # Repeated ids count once. Returns the number of rows deleted.
      def delete_many(ids)
        return 0 if ids.empty?

        require_id!
        run_batches(Batches.plan(ids.uniq, width: 1, max_binds: max_binds)) do |batch|
          statements.bulk_delete(batch.size).call(database, batch)
        end
      end

      private

      # The names come from the first row and every row gives its values in that order. The stamps are read once,
      # so all the rows of a call carry the same instant.
      def insert_values(rows)
        check_same_fields!(rows)
        stamps = timestamps_for(*Statements::STAMPS)
        complete = mapper.model? ? model_rows(rows, stamps) : data_rows(rows, stamps)
        names = complete.first.keys
        [names, complete.map { |row| names.map { row.fetch(it) } }]
      end

      def check_same_fields!(rows)
        names = rows.first.keys
        raise ArgumentError, "insert_many needs at least one field" if names.empty?

        index = rows.index { |row| row.size != names.size || !names.all? { row.key?(it) } }
        raise ArgumentError, "insert_many: row #{index} has other fields than row 0" if index
      end

      def data_rows(rows, stamps)
        rows.first.each_key { writable_member(it) }
        rows.map { it.merge(stamps) }
      end

      def model_rows(rows, stamps)
        rows.map do |attrs|
          attrs.each_key { refuse_managed(it) }
          model_row(attrs, stamps)
        end
      end

      # The record is built with its id and stamps, so its types are checked before any statement runs.
      def model_row(attrs, stamps)
        record = mapper.entity.new(**attrs, **generated_id, **stamps)
        row = mapper.row_for(record)
        row.delete(:id) if row[:id].nil?
        row
      end

      # A single batch is one statement, atomic on its own; several need the transaction. Inside an open
      # transaction, the one the caller opened is reused.
      def run_batches(batches, &)
        translate_violations { batches.size == 1 ? batches.sum(&) : transaction { batches.sum(&) } }
      end
    end
  end
end
