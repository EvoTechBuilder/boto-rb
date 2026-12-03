# frozen_string_literal: true

module Boto
  module Migration
    # Checks the pending migrations before any SQL runs. Sequel.migration files are not checked: they run as before.
    class Plan
      def initialize(db, dir, ids:)
        @db = db
        @dir = dir
        @ids = ids
      end

      def check_migrate!(names)
        tables = Recorders::TableState.new(@db)
        problems = names.flat_map do |name|
          definition = load_definition(name)
          next migrate_problems(name, definition, tables) if definition.is_a?(Dsl::Definition)

          tables.unknown!
          []
        end
        raise PlanError.new(problems) if problems.any?
      end

      def check_rollback!(names)
        problems = names.flat_map do |name|
          definition = load_definition(name)
          next [] unless definition.is_a?(Dsl::Definition)

          tables = Recorders::TableState.new(@db)
          recorder(name, tables).record(definition.block).rollback_problems.map { describe(name, _1) }
        end
        raise IrreversibleError, problems.join("\n") if problems.any?
      end

      private

      def migrate_problems(name, definition, tables)
        recorder(name, tables).record(definition.block).problems.map { describe(name, _1) }
      end

      # Sequel's loader, minus the TimestampMigrator constructor: that one creates the schema table, and a plan runs no SQL.
      def load_definition(name)
        Sequel::Migrator::MUTEX.synchronize do
          migrations = Sequel::Migration.descendants
          before = migrations.size
          load(File.join(@dir, name))
          loaded = migrations.pop(migrations.size - before).last
          forget(loaded)
          loaded
        end
      end

      def forget(migration)
        return unless migration.is_a?(Class) && migration.name && Object.const_defined?(migration.name)

        Object.send(:remove_const, migration.name)
      end

      def recorder(name, tables)
        Recorders::Recorder.new(file: File.join(@dir, name), ids: @ids, tables: tables)
      end

      def describe(name, problem)
        "#{name}:#{problem.line}: #{problem.message}"
      end
    end
  end
end
