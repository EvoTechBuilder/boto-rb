# frozen_string_literal: true

require "test_helper"

module Boto
  module Jobs
    # Shared by the SQLite and PostgreSQL classes; the pool comes from JobDatabases.open (schema already applied).
    module SchemaTests
      TABLES = %i[boto_jobs boto_job_schedules boto_job_instances boto_job_steps].freeze

      def test_applying_twice_changes_nothing
        assert_nil Schema.apply(@pool)
        Schema.apply(@pool)

        assert_equal migration_count, @pool.query(Schema::CONTROL_TABLE).count
        TABLES.each { assert_includes @pool.schema.tables, it }
      end

      def test_the_queue_has_partial_indexes_for_queued_and_running_jobs
        definitions = JobDatabases.index_definitions(@pool, :boto_jobs)

        assert_match(/WHERE .*'queued'/, definitions.fetch("boto_jobs_queued_idx"))
        assert_match(/WHERE .*'running'/, definitions.fetch("boto_jobs_running_idx"))
      end

      private

      def migration_count
        Dir.glob("*.rb", base: Schema::MIGRATIONS_DIR).size
      end
    end

    class SchemaSqliteTest < Minitest::Test
      include JobDatabases::JobDatabaseTests
      include SchemaTests

      def database_url = JobsTestHelper::SQLITE_MEMORY_URL

      def test_a_queue_lookup_uses_the_queued_index
        rows = @pool.select(<<~SQL)
          EXPLAIN QUERY PLAN SELECT id FROM boto_jobs
          WHERE status = 'queued' AND queue = 'default' ORDER BY priority, run_at, id LIMIT 1
        SQL

        assert_match(/boto_jobs_queued_idx/, rows.map(&:last).join)
      end
    end

    class SchemaPostgresTest < Minitest::Test
      include JobDatabases::JobDatabaseTests
      include SchemaTests

      def database_url = postgres_url_or_skip
    end
  end
end
