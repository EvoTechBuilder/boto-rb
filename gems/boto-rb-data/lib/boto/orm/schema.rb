# frozen_string_literal: true

module Boto
  module Orm
    # What the database says about its tables. One per pool; the reads go through the pool, one statement at a time.
    class Schema
      # Called by Pool#initialize, the only place a Schema is built.
      def self.for(pool)
        case pool.dialect.name
        when :postgres then Postgres.new(pool)
        when :sqlite then Sqlite.new(pool)
        end
      end

      def initialize(pool)
        @pool = pool
      end

      # One lookup for every table by default; a backend that can answer in one statement overrides it.
      def columns_by_table
        tables.to_h { [_1, columns(_1)] }
      end

      private

      def build_column(name, db_type, nullable, default, primary_key)
        lowercase = db_type.downcase
        Column.new(name: name.to_sym, type: ColumnType.for(lowercase), db_type: lowercase,
                   null: nullable, default: default, primary_key: primary_key)
      end
    end
  end
end
