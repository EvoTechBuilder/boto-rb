# frozen_string_literal: true

module Boto
  class Repository
    # Writes for models. The record is built first, so an invalid one raises before any statement reaches the
    # database. Relationships come in as objects (category: category) and the model fills the foreign key.
    module ModelWriting
      private

      def create_model(attrs)
        values = symbolized(attrs)
        values.each_key { refuse_managed(it) }
        record = mapper.entity.new(**values, **generated_id, **timestamps_for(:created_at, :updated_at))
        row = mapper.row_for(record)
        row.delete(:id) if row[:id].nil?
        inserted = translate_violations { statements.insert(row.keys).call(database, row.values) }
        return record unless id?

        record.id ? record : record.with(id: inserted)
      end

      # Checks and writes only the names given (plus updated_at): the rest of the row is not read or rewritten.
      def update_model(id, attrs)
        values = symbolized(attrs)
        values.each_key { refuse_managed(it) }
        return find(id) if values.empty?

        columns = mapper.changes(values).merge(timestamps_for(:updated_at))
        run_update(columns.keys, columns.values, id)
      end

      def symbolized(attrs) = attrs.transform_keys(&:to_sym)

      def generated_id
        generator = id? && id_generator
        generator ? { id: generator.call } : {}
      end
    end
  end
end
