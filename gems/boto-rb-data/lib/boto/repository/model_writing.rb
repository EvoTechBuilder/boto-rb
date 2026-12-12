# frozen_string_literal: true

module Boto
  class Repository
    # Writes for models. The record is built first, so an invalid one raises before any statement reaches the
    # database. Relationships come in as objects (category: category) and the model fills the foreign key.
    module ModelWriting
      private

      def create_model(attrs)
        values = symbolized(attrs)
        values.each_key { refuse_managed(_1) }
        record = mapper.entity.new(**values.merge(generated_id, timestamps_for(:created_at, :updated_at)))
        row = mapper.row_for(record)
        row.delete(:id) if row[:id].nil?
        inserted = translate_violations { statements.insert(row.keys).call(database, row.values) }
        return record unless id?

        record.id ? record : record.with(id: inserted)
      end

      def update_model(id, attrs)
        values = symbolized(attrs)
        values.each_key { refuse_managed(_1) }
        current = find(id)
        return current if current.nil? || values.empty?

        record = current.with(**values.merge(timestamps_for(:updated_at)))
        row = mapper.row_for(record).except(:id, :created_at)
        translate_violations { statements.update(row.keys).call(database, [*row.values, id]) }
        record
      end

      def symbolized(attrs) = attrs.transform_keys(&:to_sym)

      def generated_id
        generator = id? && id_generator
        generator ? { id: generator.call } : {}
      end

      # Injected through id_generator=, so a test can fix the ids; the default follows the project's ids.
      def id_generator
        @id_generator || Mapping::IdGenerator.for(mapper.entity.compile!.ids)
      end
    end
  end
end
