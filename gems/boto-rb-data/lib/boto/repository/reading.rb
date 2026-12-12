# frozen_string_literal: true

module Boto
  class Repository
    # Read methods, included into every repository. Filter keys and order fields are checked against the entity
    # before they reach the statements, so a value from a request can never pick a column the entity does not declare.
    module Reading
      NO_BINDS = [].freeze
      QUERY_BLOCK_MESSAGE = "query no longer takes a block since Boto 3.0: " \
                            "chain the builder, e.g. query.where(...).order(...).all"

      def find(id, includes: nil)
        require_id!
        row = nil
        statements.find.each(database, [id]) { row = _1 }
        row && reader.entity(row, includes)
      end

      def find!(id, includes: nil)
        find(id, includes:) || raise(NotFound.new(mapper.entity, id))
      end

      def all(order: nil, limit: nil, offset: nil, includes: nil)
        select_rows({}, order: order, limit: limit, offset: offset, includes: includes)
      end

      # order, limit, offset and includes are reserved: a field with one of these names is filtered with
      # find_by_<field> or query, because the keyword configures the query instead.
      def where(order: nil, limit: nil, offset: nil, includes: nil, **filters)
        select_rows(filters, order: order, limit: limit, offset: offset, includes: includes)
      end

      # Goes through select_rows, not #where, so a field named order still filters.
      def find_by(member, value, includes: nil)
        select_rows({ member => value }, order: nil, limit: 1, offset: nil, includes: includes).first
      end

      def exists?(**filters)
        filtered(filters).exists?
      end

      def count(**filters)
        return statements.count.call(database, NO_BINDS).first.first if filters.empty?

        filtered(filters).count
      end

      # The builder of this repository: its finals run through a QueryExecutor on the current connection.
      def query
        raise ArgumentError, QUERY_BLOCK_MESSAGE if block_given?

        statements.query(QueryExecutor.new(database, reader, mapper: mapper, clock: clock))
      end

      private

      def filtered(filters)
        builder = query
        filters.empty? ? builder : builder.where(**filters)
      end

      def select_rows(filters, order:, limit:, offset:, includes:)
        validate_bounds(limit, offset)
        sorting = sorting_for(order)
        rows = if plain_filters?(filters)
                 cached_rows(filters, sorting, limit, offset)
               else
                 uncached_rows(filters, sorting, limit, offset)
               end
        reader.entities(rows, includes)
      end

      # The SQL of a plain equality does not depend on the values, so one statement serves every call of the shape.
      def cached_rows(filters, sorting, limit, offset)
        key = [filters.keys.map { mapper.member(_1) }, sorting, !limit.nil?, !offset.nil?]
        statement = statements.wheres.fetch(key) { compile_select(filters, sorting, limit, offset).first }
        statement.call(database, bind_values(filters, limit, offset))
      end

      # nil, Array and Range change the SQL (IS NULL, IN with one bind per item, BETWEEN), so they compile on each call.
      def uncached_rows(filters, sorting, limit, offset)
        statement, binds = compile_select(filters, sorting, limit, offset)
        statement.call(database, binds)
      end

      def compile_select(filters, sorting, limit, offset)
        builder = filtered(filters).order(*(sorting || statements.default_order))
        builder = builder.limit(limit) if limit
        builder = builder.offset(offset) if offset
        sql, binds = builder.to_sql
        [Boto::Orm::Statement.new(sql: sql, arity: binds.size, kind: :select, decoders: reader.decoders), binds]
      end

      def bind_values(filters, limit, offset)
        binds = filters.values
        binds << limit if limit
        binds << offset if offset
        binds
      end

      def plain_filters?(filters)
        filters.each_value { |value| return false if value.nil? || value.is_a?(Array) || value.is_a?(Range) }
        true
      end

      def sorting_for(order)
        fields = Array(order)
        fields.empty? ? nil : fields.map { mapper.member(_1) }
      end

      def validate_bounds(limit, offset)
        non_negative(limit, :limit) if limit
        non_negative(offset, :offset) if offset
      end

      def non_negative(value, option)
        return value if value.is_a?(Integer) && value >= 0

        raise ArgumentError, "#{option} must be a non-negative Integer"
      end
    end
  end
end
