# frozen_string_literal: true

module Boto
  module Migration
    # Checks the pending migrations before any SQL runs: the whole run stops at the first problem found anywhere.
    class Plan
      def initialize(pool, dir, ids:)
        @pool = pool
        @dir = dir
        @ids = ids
      end

      def check_migrate!(names)
        tables = Recorders::TableState.new(@pool)
        problems = names.flat_map { migrate_problems(_1, tables) }
        raise PlanError.new(problems) if problems.any?
      end

      def check_rollback!(names)
        problems = names.flat_map do |name|
          tables = Recorders::TableState.new(@pool)
          recorder(name, tables).record(definition(name).block).rollback_problems.map { describe(name, _1) }
        end
        raise IrreversibleError, problems.join("\n") if problems.any?
      end

      private

      def migrate_problems(name, tables)
        recorder(name, tables).record(definition(name).block).problems.map { describe(name, _1) }
      end

      def definition(name)
        Loader.definition(File.join(@dir, name), ids: @ids)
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
