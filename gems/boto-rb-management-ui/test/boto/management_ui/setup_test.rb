# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Boto
  module ManagementUi
    class SetupTest < Minitest::Test
      TOKEN = Setup::TOKEN_VARIABLE
      DATABASE = Setup::DATABASE_VARIABLE
      USERS = Setup::USERS_VARIABLE
      RETENTION = Setup::RETENTION_VARIABLE
      REQUIRED = { TOKEN => "abc", DATABASE => "sqlite:///tmp/unused.sqlite3", USERS => "ana:$scrypt$v1$x" }.freeze

      def test_development_never_checks_the_boot_requirements
        setup_for(env: {}).check!
      end

      def test_production_with_everything_passes_the_check
        setup_for(env_name: "production", env: REQUIRED).check!
      end

      def test_production_names_each_missing_variable_in_order
        REQUIRED.each_key do |name|
          env = REQUIRED.except(name)
          error = assert_raises(ArgumentError) { setup_for(env_name: "production", env:).check! }

          assert_equal format(Setup::MISSING_MESSAGE, variable: name), error.message
        end
      end

      def test_production_reports_the_first_missing_variable_when_several_are_missing
        error = assert_raises(ArgumentError) { setup_for(env_name: "production", env: {}).check! }

        assert_equal format(Setup::MISSING_MESSAGE, variable: TOKEN), error.message
      end

      def test_empty_variable_counts_as_missing
        env = REQUIRED.merge(TOKEN => "")
        error = assert_raises(ArgumentError) { setup_for(env_name: "production", env:).check! }

        assert_equal format(Setup::MISSING_MESSAGE, variable: TOKEN), error.message
      end

      def test_token_is_nil_when_unset_or_empty
        assert_nil setup_for(env: {}).token
        assert_nil setup_for(env: { TOKEN => "" }).token
        assert_equal "abc", setup_for(env: { TOKEN => "abc" }).token
      end

      def test_public_ingest_only_on_exact_one
        assert_predicate setup_for(env: { Setup::PUBLIC_INGEST_VARIABLE => "1" }), :public_ingest?
        refute_predicate setup_for(env: { Setup::PUBLIC_INGEST_VARIABLE => "true" }), :public_ingest?
        refute_predicate setup_for(env: {}), :public_ingest?
      end

      def test_retention_defaults_when_unset_or_empty
        assert_equal({ metrics: 7, traces: 3 }, setup_for.retention_days)
        assert_equal({ metrics: 7, traces: 3 }, setup_for(env: { RETENTION => "" }).retention_days)
      end

      def test_retention_reads_metrics_then_traces
        assert_equal({ metrics: 14, traces: 7 }, setup_for(env: { RETENTION => "14,7" }).retention_days)
      end

      def test_retention_refuses_anything_but_two_positive_integers
        ["7", "a,b", "0,3", "7,-1", "7,3,1", "7;3"].each do |value|
          error = assert_raises(ArgumentError) { setup_for(env: { RETENTION => value }).retention_days }

          assert_includes error.message, value.inspect
        end
      end

      def test_users_reads_name_hash_pairs
        env = { USERS => "ana:$scrypt$v1$a=,bruno:$scrypt$v1$b==" }

        assert_equal({ "ana" => "$scrypt$v1$a=", "bruno" => "$scrypt$v1$b==" }, setup_for(env:).users)
      end

      def test_users_is_empty_when_unset
        assert_equal({}, setup_for(env: {}).users)
      end

      def test_users_refuses_a_malformed_pair_without_showing_the_hash
        ["ana", "ana:", ":$scrypt$v1$secret", "ana:$scrypt$v1$secret,bruno"].each do |value|
          error = assert_raises(ArgumentError) { setup_for(env: { USERS => value }).users }

          assert_equal Setup::USERS_MESSAGE, error.message
          refute_includes error.message, "secret"
        end
      end

      def test_users_refuses_a_repeated_name
        error = assert_raises(ArgumentError) { setup_for(env: { USERS => "ana:h1,ana:h2" }).users }

        assert_equal Setup::DUPLICATE_USER_MESSAGE, error.message
      end

      def test_development_store_is_in_memory
        store = setup_for(env_name: "development").store

        assert_instance_of Boto::ManagementUi::Monitor::MemoryStore, store
      end

      def test_production_store_is_sql_with_the_schema_applied
        Dir.mktmpdir do |dir|
          store = setup_for(env_name: "production", env: { DATABASE => "sqlite://#{dir}/m.sqlite3" }).store

          assert_instance_of Boto::ManagementUi::Monitor::SqlStore, store
          disconnect(store)
          assert_monitor_tables(dir)
        end
      end

      def test_production_store_refuses_a_missing_database_url
        error = assert_raises(ArgumentError) { setup_for(env_name: "production", env: {}).store }

        assert_equal format(Setup::MISSING_MESSAGE, variable: DATABASE), error.message
      end

      private

      def setup_for(env_name: "test", env: {})
        Setup.new(env_name:, env:)
      end

      # The store keeps its pool private; the test closes it so the tmpdir can go.
      def disconnect(store)
        store.instance_variable_get(:@database).disconnect
      end

      def assert_monitor_tables(dir)
        database = Boto::Orm.connect(Boto::Database::SqliteUrl.from_path("#{dir}/m.sqlite3"))

        assert_includes database.schema.tables, :boto_monitor_series
      ensure
        database&.disconnect
      end
    end
  end
end
