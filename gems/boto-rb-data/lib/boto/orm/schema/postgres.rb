# frozen_string_literal: true

module Boto
  module Orm
    class Schema
      # pg_catalog, limited to the current schema. Names are cast to text: the driver has no Ruby type for `name`.
      class Postgres < Schema
        TABLES_SQL = <<~SQL
          SELECT c.relname::text
          FROM pg_catalog.pg_class c
          JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
          WHERE n.nspname = current_schema() AND c.relkind IN ('r', 'p')
          ORDER BY c.relname
        SQL

        # One statement for all tables; $1 narrows it to one table, or NULL for every table.
        COLUMNS_SQL = <<~SQL
          SELECT c.relname::text, a.attname::text, format_type(a.atttypid, a.atttypmod), NOT a.attnotnull,
                 pg_get_expr(d.adbin, d.adrelid),
                 EXISTS (SELECT 1 FROM pg_catalog.pg_constraint k
                         WHERE k.conrelid = a.attrelid AND k.contype = 'p' AND a.attnum = ANY (k.conkey))
          FROM pg_catalog.pg_attribute a
          JOIN pg_catalog.pg_class c ON c.oid = a.attrelid
          JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
          LEFT JOIN pg_catalog.pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
          WHERE n.nspname = current_schema() AND c.relkind IN ('r', 'p')
            AND a.attnum > 0 AND NOT a.attisdropped
            AND ($1::text IS NULL OR c.relname = $1::text)
          ORDER BY c.relname, a.attnum
        SQL

        # The key columns are the index's attnums in key order (indkey), looked up in pg_attribute.
        INDEXES_SQL = <<~SQL
          SELECT i.relname::text, ix.indisunique,
                 ARRAY(SELECT a.attname::text
                       FROM unnest(ix.indkey::int2[]) WITH ORDINALITY AS k(attnum, pos)
                       JOIN pg_catalog.pg_attribute a ON a.attrelid = ix.indrelid AND a.attnum = k.attnum
                       ORDER BY k.pos)::text[]
          FROM pg_catalog.pg_index ix
          JOIN pg_catalog.pg_class t ON t.oid = ix.indrelid
          JOIN pg_catalog.pg_class i ON i.oid = ix.indexrelid
          JOIN pg_catalog.pg_namespace n ON n.oid = t.relnamespace
          WHERE n.nspname = current_schema() AND t.relname = $1::text
          ORDER BY i.relname
        SQL

        # shortcut: one-column keys only (the DDL makes no others), upgrade when a composite key must be read.
        FOREIGN_KEYS_SQL = <<~SQL
          SELECT a.attname::text, rt.relname::text, ra.attname::text, k.confdeltype::text
          FROM pg_catalog.pg_constraint k
          JOIN pg_catalog.pg_class t ON t.oid = k.conrelid
          JOIN pg_catalog.pg_namespace n ON n.oid = t.relnamespace
          JOIN pg_catalog.pg_class rt ON rt.oid = k.confrelid
          JOIN pg_catalog.pg_attribute a ON a.attrelid = k.conrelid AND a.attnum = k.conkey[1]
          JOIN pg_catalog.pg_attribute ra ON ra.attrelid = k.confrelid AND ra.attnum = k.confkey[1]
          WHERE k.contype = 'f' AND array_length(k.conkey, 1) = 1
            AND n.nspname = current_schema() AND t.relname = $1::text
          ORDER BY k.conname
        SQL
        # confdeltype codes: a is NO ACTION (nil here), r RESTRICT, c CASCADE, n SET NULL.
        ON_DELETE = { "a" => nil, "r" => :restrict, "c" => :cascade, "n" => :set_null }.freeze

        def tables
          @pool.select(TABLES_SQL).map { _1.first.to_sym }
        end

        def foreign_keys(table)
          @pool.select(FOREIGN_KEYS_SQL, [table.to_s]).map { foreign_key_from(_1) }
        end

        def columns(table)
          @pool.select(COLUMNS_SQL, [table.to_s]).map { column_from(_1) }
        end

        def columns_by_table
          @pool.select(COLUMNS_SQL, [nil]).each_with_object({}) do |row, by_table|
            (by_table[row.first.to_sym] ||= []) << column_from(row)
          end
        end

        def indexes(table)
          @pool.select(INDEXES_SQL, [table.to_s]).map do |name, unique, columns|
            Index.new(name: name.to_sym, columns: columns.map(&:to_sym).freeze, unique: unique)
          end
        end

        private

        # Row: table, name, format_type, not null (as nullable), default expression, in the primary key.
        def column_from(row)
          _table, name, db_type, nullable, default, primary_key = row
          build_column(name, db_type, nullable, default, primary_key)
        end

        # Row: column, referenced table, referenced column, on delete code.
        def foreign_key_from(row)
          column, target, target_column, on_delete = row
          ForeignKey.new(column: column.to_sym, table: target.to_sym, target_column: target_column.to_sym,
                         on_delete: ON_DELETE.fetch(on_delete) { raise Error, "unsupported ON DELETE action" })
        end
      end
    end
  end
end
