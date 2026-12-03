# frozen_string_literal: true

module Boto
  module Migration
    module Recorders
      # The `t` inside alter_table while the migration is only recorded: one step per call, as AlterTable records them.
      class AlterRecorder
        def initialize(recorder, table)
          @recorder = recorder
          @table = table
        end

        def add(name, type, **options)
          @recorder.guard do
            Database::TypeCatalog.check!(type, options)
            column = add_column(name)
            @recorder.step("add #{@table}.#{column}")
          end
        end

        def drop(name)
          @recorder.guard do
            column = Dsl::Identifier.check!(name)
            @recorder.require_column(@table, column)
            @recorder.tables.drop_column(@table, column)
            @recorder.step("drop #{@table}.#{column}", reversible: false)
          end
        end

        def rename(old_name, new_name)
          @recorder.guard do
            old_column = Dsl::Identifier.check!(old_name)
            @recorder.require_column(@table, old_column)
            new_column = Dsl::Identifier.check!(new_name)
            @recorder.tables.rename_column(@table, old_column, new_column)
            @recorder.step("rename #{@table}.#{old_column}", reversible: false)
          end
        end

        def index(columns, unique: false)
          @recorder.guard do
            names = @recorder.check_columns(@table, columns)
            @recorder.step("index #{Dsl::Identifier.index_name(@table, names)}")
          end
        end

        def native(name, _sql)
          @recorder.guard do
            column = add_column(name)
            @recorder.step("native #{@table}.#{column}")
          end
        end

        def references(name, **options)
          reference = @recorder.reference(@table, name, **options)
          @recorder.step("references #{@table}.#{reference.column}") if reference
        end

        private

        def add_column(name)
          Dsl::Identifier.check!(name).tap { @recorder.tables.add_column(@table, _1) }
        end
      end
    end
  end
end
