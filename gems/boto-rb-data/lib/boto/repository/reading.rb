# frozen_string_literal: true

module Boto
  class Repository
    # Read methods, extended into every repository. Filter keys and order fields are checked against the entity
    # before they reach Sequel, so a value from a request can never pick a column the entity does not declare.
    module Reading
      DEFAULT_ORDER = :id

      def find(id, includes: nil)
        require_id!
        first_row(where_dataset(id: id), includes)
      end

      def find!(id, includes: nil)
        find(id, includes:) || raise(NotFound.new(mapper.entity, id))
      end

      def all(order: nil, limit: nil, offset: nil, includes: nil)
        select_rows(dataset, order: order, limit: limit, offset: offset, includes: includes)
      end

      # order, limit, offset and includes are reserved: a field with one of these names is filtered with
      # find_by_<field> or query, because the keyword configures the query instead.
      def where(order: nil, limit: nil, offset: nil, includes: nil, **filters)
        select_rows(where_dataset(filters), order: order, limit: limit, offset: offset, includes: includes)
      end

      # Goes through select_rows, not #where, so a field named order still filters.
      def find_by(member, value, includes: nil)
        select_rows(where_dataset({ member => value }), limit: 1, includes: includes).first
      end

      def exists?(**filters)
        !where_dataset(filters).empty?
      end

      def count(**filters)
        where_dataset(filters).count
      end

      private

      # Escape hatch for queries the basics do not cover: the block gets the table dataset and returns one.
      def query
        map_rows(yield(dataset), nil)
      end

      def where_dataset(filters)
        return dataset if filters.empty?

        dataset.where(filters.to_h { |key, value| [mapper.member(key), value] })
      end

      def select_rows(source, order: nil, limit: nil, offset: nil, includes: nil)
        rows = source.order(*order_fields(order))
        rows = rows.limit(non_negative(limit, :limit)) if limit
        rows = rows.offset(non_negative(offset, :offset)) if offset
        map_rows(rows, includes)
      end

      def order_fields(order)
        fields = Array(order)
        return fields.map { mapper.member(_1) } unless fields.empty?

        id? ? [DEFAULT_ORDER] : primary_key_columns
      end

      def non_negative(value, option)
        return value if value.is_a?(Integer) && value >= 0

        raise ArgumentError, "#{option} must be a non-negative Integer"
      end

      def first_row(source, includes)
        row = source.first
        return unless row
        return build_row(row) unless includes

        map_rows([row], includes).first
      end

      # Without includes the rows go straight to the mapper (the hot path); with them, the relationships load
      # first, because a model takes them in its constructor.
      def map_rows(source, includes)
        return source.map { build_row(_1) } unless includes

        rows = source.to_a
        preloaded = Including.preload(mapper, rows, includes)
        rows.map { build_row(Including.attach(_1, preloaded)) }
      end

      def build_row(row)
        mapper.build(row)
      rescue Boto::Model::Invalid => error
        label = row.key?(:id) ? "#{name} (id #{row[:id]})" : name.to_s
        raise Boto::Model::Invalid.new([{ field: label, message: error.message }])
      end
    end
  end
end
