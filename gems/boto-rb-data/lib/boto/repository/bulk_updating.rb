# frozen_string_literal: true

module Boto
  class Repository
    # Bulk updates. Every row is checked as update checks it, before any statement runs. PostgreSQL takes the rows of
    # one shape in one UPDATE ... FROM (VALUES ...) per batch; SQLite takes one UPDATE per row.
    module BulkUpdating
      # Each row is a Hash with its id and the fields it changes. Returns the rows updated; an id that does not exist
      # does not count.
      def update_many(rows)
        return 0 if rows.empty?

        require_id!
        stamp = timestamps_for(*Statements::UPDATED_AT)
        groups = update_groups(rows, stamp)
        run_batches(groups.flat_map { |names, items| update_batches(names, items) }) do |names, batch|
          update_batch(names, batch)
        end
      end

      private

      # Rows with the same fields are one shape, whatever their order: the names are sorted.
      def update_groups(rows, stamp)
        rows.each_with_index.with_object({}) do |(row, index), groups|
          names, item = update_item(row, index, stamp)
          (groups[names] ||= []) << item
        end
      end

      # One row as [names, [id, *values]], the values in the order of its sorted names.
      def update_item(row, index, stamp)
        attrs = symbolized(row)
        id = attrs.delete(:id)
        raise ArgumentError, "update_many: row #{index} has no id" if id.nil?
        raise ArgumentError, "update_many: row #{index} has no fields to update" if attrs.empty?

        columns = checked_fields(attrs).merge(stamp)
        names = columns.keys.sort
        [names, [id, *columns.values_at(*names)]]
      end

      # A model checks the fields given, without reading the records, as update_model does; Data checks the names.
      def checked_fields(attrs)
        attrs.each_key { mapper.model? ? refuse_managed(it) : writable_member(it) }
        mapper.model? ? mapper.changes(attrs) : attrs
      end

      # PostgreSQL: a batch is one statement, so it is cut to the bind limit. SQLite: one UPDATE per row, each row a
      # batch of its own, and the batches share the transaction.
      def update_batches(names, items)
        batches = if statements.returning?
                    Batches.plan(items, width: names.size + 1, max_binds: max_binds)
                  else
                    items.each_slice(1)
                  end
        batches.map { [names, it] }
      end

      def update_batch(names, batch)
        return statements.update_from(names, batch.size).call(database, batch.flatten(1)) if statements.returning?

        statement = statements.update(names)
        batch.sum { |id, *values| statement.call(database, [*values, id]) }
      end
    end
  end
end
