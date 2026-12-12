# frozen_string_literal: true

module Boto
  module Orm
    class Ddl
      # SQLite's recipe for the changes ALTER TABLE cannot make: a new table with the rows copied in, the old one
      # dropped, the new one renamed. It opens its own BEGIN, on the connection it holds: PRAGMA foreign_keys does
      # nothing inside a transaction, so it is switched off before the pool's transaction could open.
      class SqliteRebuild
        TEMP_SUFFIX = "__boto_rebuild"
        FOREIGN_KEYS_OFF = "PRAGMA foreign_keys = OFF"
        FOREIGN_KEYS_ON = "PRAGMA foreign_keys = ON"
        BEGIN_SQL = "BEGIN"
        COMMIT_SQL = "COMMIT"
        ROLLBACK_SQL = "ROLLBACK"
        SEQUENCE_SQL = "SELECT seq FROM sqlite_sequence WHERE name = ?"
        CLEAR_SEQUENCE_SQL = "DELETE FROM sqlite_sequence WHERE name IN (?, ?)"
        SET_SEQUENCE_SQL = "INSERT INTO sqlite_sequence (name, seq) VALUES (?, ?)"
        NESTED_MESSAGE = "SQLite table rebuild cannot run inside a transaction"
        VIOLATION_MESSAGE = "rows violate the new foreign key"

        def initialize(pool, table)
          @pool = pool
          @table = table.to_sym
          @generator = Sqlite.new(pool.dialect)
        end

        # The block gets the table as it is now and returns the table to build.
        def call
          raise Error, NESTED_MESSAGE if @pool.current_hold

          Guard.check!(@pool, @table)
          old_definition = Definition.read(@pool, @table)
          new_definition = Definition.prune(yield(old_definition))
          @pool.with_connection { swap(_1, old_definition, new_definition) }
        end

        private

        def swap(adapter, old_definition, new_definition)
          adapter.execute(FOREIGN_KEYS_OFF)
          transaction(adapter) { replace(adapter, old_definition, new_definition) }
        ensure
          adapter.execute(FOREIGN_KEYS_ON)
        end

        def transaction(adapter)
          adapter.execute(BEGIN_SQL)
          yield
          adapter.execute(COMMIT_SQL)
        rescue Exception
          rollback(adapter)
          raise
        end

        # SQLite ends the transaction by itself on some errors (a full disk, a lock); the first error is the one to raise.
        def rollback(adapter)
          adapter.execute(ROLLBACK_SQL)
        rescue Error
          nil
        end

        def replace(adapter, old_definition, new_definition)
          sequence = sequence_of(adapter, old_definition)
          statements(old_definition, new_definition).each { adapter.execute(_1) }
          restore_sequence(adapter, old_definition, sequence)
          check_foreign_keys(adapter)
        end

        def statements(old_definition, new_definition)
          kept = new_definition.columns.map(&:name) & old_definition.columns.map(&:name)
          [*@generator.create_table(new_definition.with(name: temp_name, indexes: [])),
           *@generator.copy_rows(@table, temp_name, kept),
           *@generator.drop_table(@table),
           *@generator.rename_table(temp_name, @table),
           *new_definition.indexes.flat_map { @generator.add_index(_1.with(table: @table)) }]
        end

        # AUTOINCREMENT keeps its counter in sqlite_sequence, which the drop of the old table clears.
        def sequence_of(adapter, definition)
          return unless identity?(definition)

          adapter.select(SEQUENCE_SQL, [@table.to_s]).first&.first
        end

        # The copy would reset the counter to the highest id kept, so an id deleted at the end would be reused.
        def restore_sequence(adapter, definition, sequence)
          return unless identity?(definition)

          adapter.execute(CLEAR_SEQUENCE_SQL, [temp_name.to_s, @table.to_s])
          adapter.execute(SET_SEQUENCE_SQL, [@table.to_s, sequence]) if sequence
        end

        def check_foreign_keys(adapter)
          return if adapter.select("PRAGMA foreign_key_check(#{@pool.dialect.quote(@table)})").empty?

          raise ForeignKeyViolation, "#{@table}: #{VIOLATION_MESSAGE}"
        end

        def identity?(definition)
          definition.columns.any?(&:identity)
        end

        def temp_name
          :"#{@table}#{TEMP_SUFFIX}"
        end
      end
    end
  end
end
