# frozen_string_literal: true

module Boto
  class Repository
    # Loads the relationships named by includes: one query per relationship, never one per row. The loaded values
    # are joined to each row by key, so a row without a match gets nil (belongs_to) or [] (has_many).
    module Including
      # index is the row position the value is matched by; values maps that key to the loaded model or models.
      Preloaded = Data.define(:name, :index, :values)
      NO_MODELS = [].freeze

      module_function

      def preload(mapper, rows, includes)
        mapper.associations_for(Array(includes)).map { load(_1, rows, mapper) }
      end

      # The relationships of one row, by name, for the model constructor.
      def attach(row, preloaded)
        preloaded.each_with_object({}) { |loaded, relations| relations[loaded.name] = loaded.values[row[loaded.index]] }
      end

      def load(association, rows, mapper)
        association.belongs_to? ? belongs_to(association, rows, mapper) : has_many(association, rows, mapper)
      end

      def belongs_to(association, rows, mapper)
        index = mapper.index_of(association.key)
        keys = rows.filter_map { _1[index] }.uniq
        related = related_rows(association, :id, keys, mapper.entity)
        Preloaded.new(name: association.name, index: index, values: related.to_h { [_1.id, _1] })
      end

      def has_many(association, rows, mapper)
        index = mapper.index_of(:id)
        keys = rows.map { _1[index] }.uniq
        related = related_rows(association, association.key, keys, mapper.entity)
        values = related.group_by { _1.to_h[association.key] }
        values.default = NO_MODELS
        Preloaded.new(name: association.name, index: index, values: values)
      end

      # owner is the model that declares the association: its project may store a model of a referenced project.
      def related_rows(association, column, keys, owner)
        return [] if keys.empty?

        Mapping::ModelLookup.repository_for!(association.target, from: owner).where(**{ column => keys })
      end
    end
  end
end
