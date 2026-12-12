# frozen_string_literal: true

module Boto
  class Repository
    # Runs the finals of a builder query (all, first, count, exists?, delete) for one repository. Rows come back as
    # entities through the reader, so a query returns the same objects as find and where.
    class QueryExecutor
      PARTIAL_SELECT_MESSAGE = "a repository query reads every column of its entity: select is not supported"

      def initialize(pool, reader)
        @pool = pool
        @reader = reader
      end

      def all(query, includes: nil)
        @reader.entities(rows_for(query), includes)
      end

      def first(query, includes: nil)
        all(query, includes: includes).first
      end

      def count(query)
        @pool.select(*query.count_sql).first.first
      end

      def exists?(query)
        !@pool.select(*query.exists_sql).empty?
      end

      def delete(query)
        @pool.execute(*query.delete_sql)
      end

      private

      def rows_for(query)
        refuse_partial_select!(query)
        sql, binds = query.to_sql
        @pool.select(sql, binds, decoders: @reader.decoders)
      end

      # The reader maps rows by position, so a row with fewer or other columns would be read as the wrong fields.
      def refuse_partial_select!(query)
        return if query.clauses.columns == @reader.columns

        raise ArgumentError, PARTIAL_SELECT_MESSAGE
      end
    end
  end
end
