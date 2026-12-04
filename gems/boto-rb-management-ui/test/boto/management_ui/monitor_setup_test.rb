# frozen_string_literal: true

require "test_helper"
require "sequel"
require "boto/database"

module Boto
  module ManagementUi
    class MonitorSetupTest < Minitest::Test
      TOKEN_VARIABLE = MonitorSetup::TOKEN_VARIABLE

      def setup
        @namespace = Module.new
      end

      def teardown
        Boto::Database::Connections.unregister(@namespace)
      end

      def test_token_is_nil_when_unset_or_empty
        assert_nil setup_for(env: {}).token
        assert_nil setup_for(env: { TOKEN_VARIABLE => "" }).token
        assert_nil setup_for(env: nil).token
      end

      def test_token_is_the_variable_value
        assert_equal "abc", setup_for(env: { TOKEN_VARIABLE => "abc" }).token
      end

      def test_development_never_checks_the_boot_requirements
        setup_for(env_name: "development").check!([])
      end

      def test_production_with_everything_passes_the_check
        setup_for(env_name: "production", env: { TOKEN_VARIABLE => "abc" }).check!(%i[auth database])
      end

      def test_production_names_the_missing_piece
        setup = setup_for(env_name: "production", env: { TOKEN_VARIABLE => "abc" })

        assert_equal MonitorSetup::AUTH_MESSAGE, assert_raises(ArgumentError) { setup.check!(%i[database]) }.message
        assert_equal MonitorSetup::DATABASE_MESSAGE,
                     assert_raises(ArgumentError) { setup.check!(%i[auth]) }.message
      end

      def test_production_refuses_a_missing_token
        setup = setup_for(env_name: "production", env: {})

        error = assert_raises(ArgumentError) { setup.check!(%i[auth database]) }

        assert_equal MonitorSetup::TOKEN_MESSAGE, error.message
      end

      def test_retention_defaults_when_not_given
        assert_equal({ metrics: 7, traces: 3 }, setup_for.retention_days(nil))
      end

      def test_retention_keeps_the_given_days_and_defaults_the_rest
        assert_equal({ metrics: 2, traces: 3 }, setup_for.retention_days({ metrics: 2 }))
      end

      def test_retention_refuses_what_is_not_positive_integers
        [{ metrics: 0 }, { traces: -1 }, { traces: 1.5 }, { days: 2 }, "7", [7]].each do |value|
          error = assert_raises(ArgumentError) { setup_for.retention_days(value) }

          assert_match(/\Agateway: retention must be/, error.message)
        end
      end

      def test_development_store_is_in_memory
        assert_instance_of Boto::ManagementUi::Monitor::MemoryStore, setup_for(env_name: "development").store(namespace: @namespace)
      end

      def test_test_env_store_is_in_memory
        assert_instance_of Boto::ManagementUi::Monitor::MemoryStore, setup_for(env_name: "test").store(namespace: @namespace)
      end

      def test_production_store_is_sql_on_the_project_database_with_the_schema_applied
        database = Sequel.sqlite
        Boto::Database::Connections.register(@namespace, database)

        store = setup_for(env_name: "production").store(namespace: @namespace)

        assert_instance_of Boto::ManagementUi::Monitor::SqlStore, store
        assert database.table_exists?(:boto_monitor_series)
      end

      def test_production_store_refuses_a_database_that_is_not_open_yet
        assert_raises(Boto::Database::MissingDatabaseError) do
          setup_for(env_name: "production").store(namespace: @namespace)
        end
      end

      private

      def setup_for(env_name: "test", env: {})
        MonitorSetup.new(env_name: env_name, env: env)
      end
    end
  end
end
