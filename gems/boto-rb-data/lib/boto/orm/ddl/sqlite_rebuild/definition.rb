# frozen_string_literal: true

module Boto
  module Orm
    class Ddl
      class SqliteRebuild
        # A table as the schema reads it, in the shape the generator writes. Reads go through the pool, so they run
        # before SqliteRebuild takes its connection.
        class Definition
          AUTOINCREMENT = /\bAUTOINCREMENT\b/i
          AUTO_INDEX_PREFIX = "sqlite_autoindex_"
          TABLE_SQL = "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?"
          REFERENCED_COLUMN = :id

          # The autoindexes that are not the key are the UNIQUE constraints; the rows do not show them.
          def self.read(pool, table)
            columns = pool.schema.columns(table)
            raise Error, "#{table}: no such table" if columns.empty?

            indexes = pool.schema.indexes(table)
            keys = columns.select(&:primary_key).map(&:name)
            uniques = unique_columns(table, indexes, keys)
            identity = autoincrement?(pool, table) && keys.size == 1
            TableDef.new(name: table.to_sym, columns: columns.map { column_def(it, keys, uniques, identity) },
                         composite_key: keys.size > 1 ? keys : nil, foreign_keys: foreign_key_defs(pool, table),
                         indexes: user_indexes(table, indexes))
          end

          # What the rebuilt table keeps of its indexes and foreign keys: the ones whose columns are still there.
          def self.prune(definition)
            names = definition.columns.map(&:name)
            definition.with(indexes: definition.indexes.select { (it.columns - names).empty? },
                            foreign_keys: definition.foreign_keys.select { names.include?(it.column) })
          end

          # Native DROP COLUMN refuses keys, UNIQUE columns and foreign keys, so those take the rebuild.
          def self.constrained?(definition, column)
            definition.foreign_keys.any? { it.column == column } ||
              definition.composite_key&.include?(column) ||
              definition.columns.any? { it.name == column && (it.primary_key || it.unique) }
          end

          def self.column_def(column, keys, uniques, identity)
            key = column.primary_key && keys.size == 1
            ColumnDef.build(column.name, column.db_type, primary_key: key, null: column.null,
                                                         default: default_of(column.default), unique: uniques.include?(column.name),
                                                         identity: identity && key)
          end

          # The default comes from PRAGMA as SQL already; nil means no DEFAULT clause.
          def self.default_of(raw)
            raw.nil? ? ColumnDef::NO_DEFAULT : RawDefault.new(raw)
          end

          # The generator writes UNIQUE on one column only, so a constraint over several columns is refused, not dropped.
          def self.unique_columns(table, indexes, keys)
            constraints = indexes.select { auto_index?(it) && it.columns.sort != keys.sort }
            return constraints.map { it.columns.first } if constraints.all? { it.columns.size == 1 }

            raise Error, "#{table}: UNIQUE over several columns cannot be rebuilt yet"
          end

          def self.autoincrement?(pool, table)
            pool.select(TABLE_SQL, [table.to_s]).any? { AUTOINCREMENT.match?(it.first) }
          end

          def self.foreign_key_defs(pool, table)
            pool.schema.foreign_keys(table).map do |key|
              unless key.target_column == REFERENCED_COLUMN
                raise Error, "#{table}: foreign key to a column other than id cannot be rebuilt yet"
              end

              ForeignKeyDef.new(column: key.column, target: key.table, on_delete: key.on_delete)
            end
          end

          def self.user_indexes(table, indexes)
            indexes.reject { auto_index?(it) }.map do |index|
              IndexDef.new(table: table.to_sym, name: index.name, columns: index.columns, unique: index.unique)
            end
          end

          def self.auto_index?(index)
            index.name.start_with?(AUTO_INDEX_PREFIX)
          end

          private_class_method :column_def, :default_of, :unique_columns, :autoincrement?, :foreign_key_defs,
                               :user_indexes, :auto_index?
        end
      end
    end
  end
end
