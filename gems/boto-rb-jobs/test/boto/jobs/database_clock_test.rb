# frozen_string_literal: true

require "test_helper"

module Boto
  module Jobs
    # Shared by the SQLite and PostgreSQL classes: the database's clock must agree with the app's within 2 s.
    module DatabaseClockTests
      WITHIN_SECONDS = 2

      def test_now_is_the_database_time_in_seconds
        now = DatabaseClock.new(@pool).now

        assert_kind_of Integer, now
        assert_in_delta Time.now.to_i, now, WITHIN_SECONDS
      end

      def test_a_write_zone_other_than_utc_does_not_move_the_clock
        pool = JobDatabases.open(database_url, time_zone: "-03:00")

        assert_in_delta Time.now.to_i, DatabaseClock.new(pool).now, WITHIN_SECONDS
      ensure
        pool&.disconnect
      end
    end

    class DatabaseClockSqliteTest < Minitest::Test
      include JobDatabases::JobDatabaseTests
      include DatabaseClockTests

      def database_url = JobsTestHelper::SQLITE_MEMORY_URL
    end

    class DatabaseClockPostgresTest < Minitest::Test
      include JobDatabases::JobDatabaseTests
      include DatabaseClockTests

      def database_url = postgres_url_or_skip
    end
  end
end
