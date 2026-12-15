# frozen_string_literal: true

module Boto
  module Orm
    class Schema
      # PRAGMA table_info and index_list. Table and index names go in as quoted identifiers, never as raw text.
      class Sqlite < Schema
        TABLES_SQL = "SELECT name FROM sqlite_master WHERE type = 'table' AND substr(name, 1, 7) <> 'sqlite_' ORDER BY name"
        # NO ACTION is the default, so it is nil here, as the DDL reads it.
        ON_DELETE = { "CASCADE" => :cascade, "RESTRICT" => :restrict, "SET NULL" => :set_null,
                      "NO ACTION" => nil }.freeze

        def tables
          @pool.select(TABLES_SQL).map { it.first.to_sym }
        end

        def columns(table)
          @pool.select("PRAGMA table_info(#{quote(table)})").map { column_from(it) }
        end

        def indexes(table)
          @pool.select("PRAGMA index_list(#{quote(table)})").map { index_from(it) }
        end

        def foreign_keys(table)
          @pool.select("PRAGMA foreign_key_list(#{quote(table)})").map { foreign_key_from(it) }
        end

        private

        def quote(name)
          @pool.dialect.quote(name)
        end

        # Row: id, seq, table, from, to (nil when the key names the parent's primary key), on_update, on_delete, match.
        def foreign_key_from(row)
          _id, _seq, target, column, target_column, _on_update, on_delete, _match = row
          ForeignKey.new(column: column.to_sym, table: target.to_sym, target_column: target_column&.to_sym,
                         on_delete: ON_DELETE.fetch(on_delete) { raise Error, "unsupported ON DELETE action" })
        end

        # Row: cid, name, type, notnull, dflt_value, pk (the position in the key, 0 when not in it).
        def column_from(row)
          _cid, name, db_type, notnull, default, primary_key = row
          build_column(name, db_type, notnull.zero?, default, primary_key.positive?)
        end

        # Row: seq, name, unique, origin, partial. The key columns come from index_info, in key order.
        def index_from(row)
          _seq, name, unique, _origin, _partial = row
          columns = @pool.select("PRAGMA index_info(#{quote(name)})").filter_map { it[2]&.to_sym }
          Index.new(name: name.to_sym, columns: columns.freeze, unique: unique == 1)
        end
      end
    end
  end
end
