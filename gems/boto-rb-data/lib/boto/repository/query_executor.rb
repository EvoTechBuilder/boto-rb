# frozen_string_literal: true

module Boto
  class Repository
    # Runs the finals of a builder query (all, first, count, exists?, delete) for one repository. Rows come back as
    # entities through the reader, so a query returns the same objects as find and where.
    class QueryExecutor
      Qualified = Boto::Orm::Query::Qualified
      PARTIAL_SELECT_MESSAGE = "a repository query reads every column of its entity: select is not supported"
      # A right or full join can leave the row of this repository out: its entities cannot be read from it.
      ROWLESS_JOINS = %i[right full].freeze
      ROWLESS_MESSAGE = "all, first and last refuse right_joins and full_joins: " \
                        "the row of this repository may be missing"

      def initialize(pool, reader, mapper:, clock:)
        @pool = pool
        @reader = reader
        @mapper = mapper
        @clock = clock
      end

      def all(query, includes: nil)
        @reader.entities(rows_for(query), includes)
      end

      def first(query, includes: nil)
        all(query, includes: includes).first
      end

      def relations? = true

      # `last` without an order sorts by id, so an entity without one refuses it.
      def id_column
        return :id if @mapper.members.include?(:id)

        raise ArgumentError, "last needs an order: #{@mapper.entity} has no id to sort by"
      end

      # The rows of the columns the query selects, decoded as all decodes them: no entity and no Hash per row.
      def values(query)
        names = read_names(query, query.clauses.columns)
        sql, binds = query.to_sql
        rows = @pool.select(sql, binds, decoders: @reader.value_reader.decoders_for(names))
        @reader.value_reader.convert(rows, names)
      end

      # One column as a flat Array: no Array per row.
      def column(query)
        name = read_names(query, query.clauses.columns).first
        value_reader = @reader.value_reader
        sql, binds = query.to_sql
        value_reader.convert_column(@pool.select_column(sql, binds, decoder: value_reader.decoder_of(name)), name)
      end

      def count(query)
        @pool.select(*query.count_sql).first.first
      end

      # The aggregates are checked before any SQL; the reader gives each value the type of its field.
      def aggregate(query, function, name)
        aggregates = @reader.aggregates
        column = ref_for(query, name)
        aggregates.check!(function, column)
        sql, binds = query.aggregate_sql(function, name)
        groups = read_names(query, query.clauses.groups)
        rows = @pool.select(sql, binds, decoders: aggregates.decoders(function, column, groups))
        return aggregates.read(function, column, rows) if groups.empty?

        aggregates.read_grouped(function, column, groups, rows)
      end

      def exists?(query)
        !@pool.select(*query.exists_sql).empty?
      end

      def delete(query)
        @pool.execute(*query.delete_sql)
      end

      # Same rules as the update by id: managed fields are refused, and updated_at is set when the entity has it.
      def update(query, values)
        refuse_managed(values)
        Violations.translate(@mapper.entity) { @pool.execute(*query.update_sql(stamped(values))) }
      end

      private

      def refuse_managed(values)
        values.each_key do |key|
          next unless Writing::MANAGED_FIELDS.include?(key)

          raise ArgumentError, %(field "#{key}" is managed by the repository)
        end
      end

      def stamped(values)
        return values unless @mapper.members.include?(:updated_at)

        values.merge(updated_at: @clock.call.getutc)
      end

      def rows_for(query)
        refuse_partial_select!(query)
        refuse_rowless_join!(query)
        sql, binds = query.to_sql
        @pool.select(sql, binds, decoders: @reader.decoders)
      end

      def refuse_rowless_join!(query)
        return unless query.clauses.joins.any? { ROWLESS_JOINS.include?(it.kind) }

        raise ArgumentError, ROWLESS_MESSAGE
      end

      # Names of this repository stay as they are. A joined column becomes a JoinedColumn, read by its repository, and
      # a column of this table is its member. The loop runs only when a Qualified name is there, so a plain query
      # allocates nothing more.
      def read_names(query, names)
        return names unless names.any?(Qualified)

        names.map { ref_for(query, it) }
      end

      def ref_for(query, name)
        return name unless name.is_a?(Qualified)

        target = query.target_of(name)
        target.nil? ? name.column : JoinedColumn.new(reader: target.reader, member: name.column)
      end

      # The reader maps rows by position, so a row with fewer or other columns would be read as the wrong fields.
      def refuse_partial_select!(query)
        return if query.clauses.columns == @reader.columns

        raise ArgumentError, PARTIAL_SELECT_MESSAGE
      end
    end
  end
end
