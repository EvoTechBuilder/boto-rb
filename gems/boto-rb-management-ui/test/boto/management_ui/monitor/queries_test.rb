# frozen_string_literal: true

require "test_helper"
require_relative "queries_examples"
require_relative "monitor_database"
require_relative "jobs_queries_examples"

module Boto
  module ManagementUi
    module Monitor
      class MemoryQueriesTest < Minitest::Test
        include QueriesExamples
        include JobsQueriesExamples

        def setup
          @clock = StoreExamples::FakeClock.new(NOW)
          @store = MemoryStore.new(clock: @clock)
        end
      end

      class SqlQueriesTest < Minitest::Test
        include QueriesExamples
        include JobsQueriesExamples

        def setup
          @clock = StoreExamples::FakeClock.new(NOW)
          @database = Boto::Orm.connect("sqlite::memory:")
          Schema.apply(@database)
          @store = SqlStore.new(database: @database, clock: @clock)
        end

        def teardown
          @database.disconnect
        end

        # Several gateway replicas on Postgres can write the same minute twice: the queries must add both rows.
        def test_duplicate_rows_of_the_same_minute_are_summed
          ingest
          row = @database.query(:boto_monitor_series).where(verb: "GET").first
          MonitorDatabase.insert(@database, :boto_monitor_series, row.reject { |key, _value| key == :id })

          route = queries.routes(service: "pedidos", period: "1h")["routes"].first
          assert_equal 2 * PEDIDOS_GET_COUNT, route["requests"]

          charts = queries.charts(service: "pedidos", period: "1h")["requests"]
          point = charts.find { |item| item["at"] == "2026-12-01T14:00:00Z" }
          assert_in_delta 2 * PEDIDOS_GET_COUNT / 60.0, point["per_second"]
        end
      end

      class SqlQueriesPostgresTest < Minitest::Test
        include QueriesExamples
        include JobsQueriesExamples

        def setup
          url = MonitorDatabase.postgres_url
          skip "set BOTO_MONITOR_TEST_POSTGRES_URL to run the queries against Postgres" unless url

          @clock = StoreExamples::FakeClock.new(NOW)
          @database = Boto::Orm.connect(url)
          MonitorDatabase.reset(@database)
          Schema.apply(@database)
          @store = SqlStore.new(database: @database, clock: @clock)
        end

        def teardown
          @database&.disconnect
        end
      end
    end
  end
end
