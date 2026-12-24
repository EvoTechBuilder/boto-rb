# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"
require_relative "monitor_database"

module Boto
  module ManagementUi
    module Monitor
      class SchemaTest < Minitest::Test
        TABLES = %i[boto_monitor_instances boto_monitor_series boto_monitor_errors boto_monitor_n_plus_ones
                    boto_monitor_traces boto_monitor_runtime].freeze
        # The migrations that existed before the browser data (up to the n+1 groups).
        MIGRATIONS_BEFORE_BROWSER_DATA = 6
        OLD_ERROR_TIME = Time.utc(2026, 12, 1, 14)
        # The jobs migrations come after the streams ones.
        JOBS_MIGRATION = "20261224000001_create_boto_monitor_jobs.rb"

        def setup
          @database = Boto::Orm.connect("sqlite::memory:")
        end

        def teardown
          @database.disconnect
        end

        def test_apply_creates_the_monitor_tables
          Schema.apply(@database)

          TABLES.each { |table| assert_includes @database.schema.tables, table, "#{table} should exist" }
        end

        def test_applying_twice_changes_nothing
          Schema.apply(@database)
          Schema.apply(@database)

          assert_equal migration_files, applied_files
        end

        def test_the_control_table_is_the_monitor_own
          Schema.apply(@database)

          refute_includes @database.schema.tables, :schema_migrations
          assert_equal migration_files, applied_files
        end

        def test_a_database_from_before_the_jobs_gets_only_the_job_tables
          Dir.mktmpdir do |dir|
            migration_files.take_while { |file| file < JOBS_MIGRATION }.each do |file|
              FileUtils.cp(File.join(Schema::MIGRATIONS_DIR, file), dir)
            end
            Schema.apply(@database, migrations_dir: dir)
            insert_old_error
            Schema.apply(@database)
          end

          assert_equal migration_files, applied_files
          assert_equal 1, @database.query(:boto_monitor_errors).count
          assert_includes @database.schema.tables, :boto_monitor_job_slots
        end

        def test_an_old_database_gets_the_browser_columns_and_keeps_its_rows
          Dir.mktmpdir do |dir|
            migration_files.first(MIGRATIONS_BEFORE_BROWSER_DATA).each do |file|
              FileUtils.cp(File.join(Schema::MIGRATIONS_DIR, file), dir)
            end
            Schema.apply(@database, migrations_dir: dir)
            insert_old_error
            Schema.apply(@database)
          end

          error = SqlStore.new(database: @database).errors("pedidos").first
          assert_equal %w[old server], [error["fingerprint"], error["source"]]
          assert_includes @database.schema.columns(:boto_monitor_series).map(&:name), :metric
        end

        private

        def migration_files
          Dir.glob("*.rb", base: Schema::MIGRATIONS_DIR).sort
        end

        def applied_files
          @database.query(Schema::CONTROL_TABLE).all.map { it[:filename] }.sort
        end

        def insert_old_error
          MonitorDatabase.insert(@database, :boto_monitor_errors,
                                 service: "pedidos", fingerprint: "old", count: 2,
                                 first_at: OLD_ERROR_TIME, last_at: OLD_ERROR_TIME, backtrace: "[]")
        end
      end

      class SchemaPostgresTest < Minitest::Test
        def setup
          url = MonitorDatabase.postgres_url
          skip "set BOTO_MONITOR_TEST_POSTGRES_URL to run the schema against Postgres" unless url

          @database = Boto::Orm.connect(url)
          MonitorDatabase.reset(@database)
        end

        def teardown
          @database&.disconnect
        end

        def test_two_concurrent_applies_both_finish
          threads = Array.new(2) { Thread.new { Schema.apply(@database) } }
          threads.each(&:value)

          assert_equal Dir.glob("*.rb", base: Schema::MIGRATIONS_DIR).size, @database.query(Schema::CONTROL_TABLE).count
        end
      end
    end
  end
end
