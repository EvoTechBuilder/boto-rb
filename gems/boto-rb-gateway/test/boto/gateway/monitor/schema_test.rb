# frozen_string_literal: true

require "test_helper"
require "sequel"
require_relative "monitor_database"

module Boto
  module Gateway
    module Monitor
      class SchemaTest < Minitest::Test
        TABLES = %i[boto_monitor_instances boto_monitor_series boto_monitor_errors boto_monitor_n_plus_ones
                    boto_monitor_traces boto_monitor_runtime].freeze

        def setup
          @database = Sequel.sqlite
        end

        def teardown
          @database.disconnect
        end

        def test_apply_creates_the_monitor_tables
          Schema.apply(@database)

          TABLES.each { |table| assert @database.table_exists?(table), "#{table} should exist" }
        end

        def test_applying_twice_changes_nothing
          Schema.apply(@database)
          Schema.apply(@database)

          assert_equal migration_files, @database[Schema::CONTROL_TABLE].select_map(:filename).sort
        end

        def test_the_control_table_is_the_monitor_own
          Schema.apply(@database)

          refute @database.table_exists?(:schema_migrations)
          assert_equal migration_files, @database[Schema::CONTROL_TABLE].select_map(:filename).sort
        end

        private

        def migration_files
          Dir.glob("*.rb", base: Schema::MIGRATIONS_DIR).sort
        end
      end

      class SchemaPostgresTest < Minitest::Test
        def setup
          url = MonitorDatabase.postgres_url
          skip "set BOTO_MONITOR_TEST_POSTGRES_URL to run the schema against Postgres" unless url

          @database = Sequel.connect(url)
          MonitorDatabase.reset(@database)
        end

        def teardown
          @database&.disconnect
        end

        def test_two_concurrent_applies_both_finish
          threads = Array.new(2) { Thread.new { Schema.apply(@database) } }
          threads.each(&:value)

          assert_equal 6, @database[Schema::CONTROL_TABLE].count
        end
      end
    end
  end
end
