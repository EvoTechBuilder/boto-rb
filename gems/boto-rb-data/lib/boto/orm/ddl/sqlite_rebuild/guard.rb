# frozen_string_literal: true

module Boto
  module Orm
    class Ddl
      class SqliteRebuild
        # Refuses a table the rebuild cannot describe: copying it would drop CHECKs, collations, generated columns,
        # triggers or composite foreign keys without a word. The migration DSL never creates these; execute can.
        module Guard
          TABLE_SQL = "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?"
          TRIGGERS_SQL = "SELECT 1 FROM sqlite_master WHERE type = 'trigger' AND tbl_name = ? LIMIT 1"
          UNSUPPORTED_CLAUSES = /\b(CHECK|COLLATE|GENERATED|AS\s*\()/i
          FOREIGN_KEY_SEQUENCE = 1

          def self.check!(pool, table)
            refuse(table, "has CHECK, COLLATE or generated columns") if unsupported_clause?(pool, table)
            refuse(table, "has triggers") if pool.select(TRIGGERS_SQL, [table.to_s]).any?
            refuse(table, "has a composite foreign key") if composite_foreign_key?(pool, table)
          end

          def self.unsupported_clause?(pool, table)
            pool.select(TABLE_SQL, [table.to_s]).any? { UNSUPPORTED_CLAUSES.match?(it.first.to_s) }
          end

          # PRAGMA foreign_key_list gives one row per column; a seq above 0 is the second column of one key.
          def self.composite_foreign_key?(pool, table)
            pool.select("PRAGMA foreign_key_list(#{pool.dialect.quote(table)})")
                .any? { it[FOREIGN_KEY_SEQUENCE].positive? }
          end

          def self.refuse(table, reason)
            raise Error, "#{table} #{reason}: SQLite cannot rebuild it without losing it; change it with execute"
          end
        end
      end
    end
  end
end
