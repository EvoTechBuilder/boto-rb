# frozen_string_literal: true

module Boto
  class Repository
    # Loads the relationships named by includes: one query per relationship, never one per row. The loaded values
    # are joined to each row by key, so a row without a match gets nil (belongs_to) or [] (has_many).
    module Including
      # column is the row column the value is matched by; values maps that key to the loaded model or models.
      Preloaded = Data.define(:name, :column, :values)
      NO_MODELS = [].freeze

      module_function

      def preload(mapper, rows, includes)
        names = Array(includes)
        return [] if names.empty?

        mapper.associations_for(names).map { load(_1, rows, mapper.entity) }
      end

      def attach(row, preloaded)
        return row if preloaded.empty?

        preloaded.each_with_object(row.dup) { |loaded, attrs| attrs[loaded.name] = loaded.values[row[loaded.column]] }
      end

      # owner is the model that declares the association: its project may store a model of a referenced project.
      def load(association, rows, owner)
        association.belongs_to? ? belongs_to(association, rows, owner) : has_many(association, rows, owner)
      end

      def belongs_to(association, rows, owner)
        keys = rows.filter_map { _1[association.key] }.uniq
        related = related_rows(association, :id, keys, owner)
        Preloaded.new(name: association.name, column: association.key, values: related.to_h { [_1.id, _1] })
      end

      def has_many(association, rows, owner)
        keys = rows.map { _1[:id] }.uniq
        related = related_rows(association, association.key, keys, owner)
        values = related.group_by { _1.to_h[association.key] }
        values.default = NO_MODELS
        Preloaded.new(name: association.name, column: :id, values:)
      end

      def related_rows(association, column, keys, owner)
        return [] if keys.empty?

        Mapping::ModelLookup.repository_for!(association.target, from: owner).where(**{ column => keys })
      end
    end
  end
end
