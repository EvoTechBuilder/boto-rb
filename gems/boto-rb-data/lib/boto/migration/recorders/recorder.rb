# frozen_string_literal: true

module Boto
  module Migration
    module Recorders
      # Runs a migration block the way Script records it, without SQL. Bad calls are reported and recording goes on,
      # so one check lists every problem in the file.
      class Recorder
        COMPOSITE_KEY_WITH_ID = "primary_key needs id: false, a table with id uses id as its primary key"

        attr_reader :tables, :problems

        def initialize(file:, ids:, tables:)
          @file = File.expand_path(file)
          @ids = ids
          @tables = tables
          @problems = []
          @reversibility = Plan::Reversibility.new
        end

        def record(block)
          instance_exec(&block)
          @problems.concat(@reversibility.mixed_problems)
          self
        end

        def rollback_problems
          @reversibility.rollback_problems
        end

        def create_table(name, id: nil, timestamps: true, &block)
          guard do
            spec = Dsl::CreateTable.new(name, ids: @ids, id: id, timestamps: timestamps)
            tables.create(spec.table, id_type: spec.id_type, timestamps: timestamps)
            block&.call(TableRecorder.new(self, spec.table))
            step("create_table #{spec.table}")
          end
        end

        def alter_table(name, &block)
          guard do
            table = Dsl::Identifier.check!(name)
            require_table(table)
            block&.call(AlterRecorder.new(self, table))
          end
        end

        def drop_table(name)
          guard do
            table = Dsl::Identifier.check!(name)
            require_table(table)
            tables.drop(table)
            step("drop_table #{table}", reversible: false)
          end
        end

        def execute(_sql)
          step("execute", reversible: false)
        end

        def up(&)
          @reversibility.up(line_of_call)
        end

        def down(&)
          @reversibility.down
        end

        # Returns the reference, or nil when its options are invalid.
        def reference(owner, name, **options)
          guard do
            reference = Dsl::Reference.new(name, **options)
            require_table(reference.table)
            require_id(reference.table)
            check_primary_key(reference) if reference.type
            tables.add_column(owner, reference.column)
            reference
          end
        end

        def check_columns(table, columns)
          Array(columns).map { Dsl::Identifier.check!(_1) }.each { require_column(table, _1) }
        end

        def check_composite_key(table, columns)
          return problem(COMPOSITE_KEY_WITH_ID) if tables.id?(table)

          check_columns(table, columns)
        end

        def require_id(table)
          return if tables.id?(table)

          problem("table #{table.inspect} has no id to reference")
        end

        def require_table(table)
          return if tables.exists?(table)

          problem("table #{table.inspect} is not created by any migration and does not exist")
        end

        def require_column(table, column)
          return if tables.column?(table, column)

          problem("column #{column.inspect} is not in table #{table.inspect}")
        end

        def step(description, reversible: true)
          @reversibility.step(description, line_of_call, reversible: reversible)
        end

        def guard
          yield
        rescue ArgumentError => e
          problem(e.message)
          nil
        end

        def problem(message)
          @problems << Plan::Problem.new(line: line_of_call, message: message)
        end

        private

        def check_primary_key(reference)
          return if tables.primary_key_matches?(reference.table, reference.type)

          problem("#{reference.table} primary key is not #{reference.type}")
        end

        def line_of_call
          caller_locations.find { File.expand_path(_1.path) == @file }&.lineno || 0
        end
      end
    end
  end
end
