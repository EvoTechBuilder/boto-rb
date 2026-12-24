# frozen_string_literal: true

require "test_helper"
require_relative "batch_fixture"
require_relative "store_examples"
require_relative "job_actions_examples"
require_relative "monitor_database"

module Boto
  module ManagementUi
    module Monitor
      class SqlStoreTest < Minitest::Test
        include StoreExamples

        def setup
          @clock = FakeClock.new(NOW)
          @database = Boto::Orm.connect("sqlite::memory:")
          Schema.apply(@database)
          @store = SqlStore.new(database: @database, clock: @clock)
        end

        def teardown
          @database.disconnect
        end

        # As the server gives it: the path is binary, and SQLite would compare it as a BLOB.
        def test_a_binary_path_finds_the_service
          @store.ingest(BatchSchema.validate(BatchFixture.batch("jobs" => BatchFixture.jobs)), received_at: NOW)
          api = Api.new(queries: Queries.new(store: @store, clock: @clock))
          get = ->(name) { api.call("REQUEST_METHOD" => "GET", "PATH_INFO" => "/services/pedidos/#{name}.json".b) }

          assert_equal 200, get.call("jobs").first
          refute_empty JSON.parse(get.call("routes").last.first)["routes"]
        end

        def test_a_job_request_with_a_binary_path_is_delivered
          jobs = BatchFixture.jobs.merge("panel_actions" => true)
          @store.ingest(BatchSchema.validate(BatchFixture.batch("jobs" => jobs)), received_at: NOW)
          request = JobRequest.new(store: -> { @store }, guard: JobRequest::Guard.new, clock: @clock)
          env = { "REQUEST_METHOD" => "POST", "PATH_INFO" => "/monitor/services/pedidos/jobs/7/retry".b,
                  "HTTP_X_BOTO_PANEL" => "1", "HTTP_ORIGIN" => "https://painel.loja", "HTTP_HOST" => "painel.loja" }

          assert_equal 202, request.call(env, user: "joao" * 40).first
          action = @store.take_job_actions("pedidos", now: NOW).first

          assert_equal [7, "retry", 128], [action["job_id"], action["action"], action["user"].size]
        end

        # Two gateway workers on Postgres can each insert the row of a key: adding to one must not touch the other.
        def test_a_duplicated_series_row_is_not_counted_twice
          ingest
          row = @database.query(:boto_monitor_series).where(kind: "routes").first
          MonitorDatabase.insert(@database, :boto_monitor_series, row.except(:id))
          ingest

          counts = @database.query(:boto_monitor_series).where(kind: "routes").all.sum { it[:count] }
          assert_equal 3 * BatchFixture.route["count"], counts
        end

        def test_trace_keeps_its_ids_spans_and_start
          ingest
          trace = @store.traces("pedidos", limit: 1).first

          assert_equal BatchFixture.trace["parent_id"], trace["parent_id"]
          assert_equal BatchFixture.trace["spans"].map { |span| span.merge("id" => nil) }, trace["spans"]
          assert_equal "2026-12-01T14:00:03Z", trace["started_at"]
        end

        def test_error_keeps_its_class_backtrace_and_first_time
          ingest
          error = @store.errors("pedidos").first

          assert_equal "Boto::Orm::ConnectionError", error["class"]
          assert_equal ["operations/orders/create.rb:18"], error["backtrace"]
          assert_equal "2026-12-01T13:50:00Z", error["first_at"]
        end

        def test_failed_batch_leaves_no_partial_rows
          @database.ddl.drop_table(:boto_monitor_traces)

          assert_raises(Boto::Orm::Error) { ingest }
          assert_empty series
          assert_empty @store.services
        end

        def test_purge_drops_the_n_plus_ones_older_than_the_traces_cut_off
          ingest("n_plus_ones" => [BatchFixture.n_plus_one, BatchFixture.n_plus_one(
            "fingerprint" => "recent", "last_at" => "2026-12-01T14:05:00Z"
          )])

          @store.purge(before_metrics: MINUTE_START, before_traces: MINUTE_START + 180)

          assert_equal ["recent"], @store.n_plus_ones("pedidos").map { |group| group["fingerprint"] }
        end

        def test_purge_drops_the_browser_series_and_errors_like_the_others
          ingest("pages" => [BatchFixture.page], "browser_calls" => [BatchFixture.browser_call],
                 "browser_errors" => [BatchFixture.browser_error])
          recent = BatchFixture.batch(
            "from" => "2026-12-01T14:05:00Z", "to" => "2026-12-01T14:05:10Z", "errors" => [], "traces" => [],
            "pages" => [BatchFixture.page("count" => 9)],
            "browser_errors" => [BatchFixture.browser_error("fingerprint" => "recent", "last_at" => "2026-12-01T14:05:05Z")]
          )
          @store.ingest(BatchSchema.validate(recent), received_at: Time.utc(2026, 12, 1, 14, 5, 10))

          @store.purge(before_metrics: MINUTE_START + 180, before_traces: MINUTE_START + 180)

          later = @store.series(service: "pedidos", from: MINUTE_START, to: MINUTE_START + 600)
          assert_equal [9], later.select { |row| row["kind"] == "page" }.map { |row| row["count"] }
          assert_empty later.select { |row| row["kind"] == "browser_call" }
          assert_equal ["recent"], @store.errors("pedidos", source: "browser").map { |error| error["fingerprint"] }
        end

        def test_purge_drops_the_streams_older_than_the_metrics_cut_off
          ingest("streams" => BatchFixture.streams)
          recent = BatchFixture.batch("from" => "2026-12-01T14:05:00Z", "to" => "2026-12-01T14:05:10Z",
                                      "streams" => BatchFixture.streams("open" => 0))
          @store.ingest(BatchSchema.validate(recent), received_at: Time.utc(2026, 12, 1, 14, 5, 10))

          @store.purge(before_metrics: MINUTE_START + 180, before_traces: MINUTE_START + 180)

          rows = @store.streams(service: "pedidos", from: MINUTE_START, to: MINUTE_START + 600)
          assert_equal [(MINUTE_START + 300).to_i], rows.map { |row| row["minute"].to_i }
        end

        def test_purge_drops_the_job_data_older_than_the_metrics_cut_off
          ingest("jobs" => BatchFixture.jobs)
          recent = BatchFixture.batch(
            "from" => "2026-12-01T14:05:00Z", "to" => "2026-12-01T14:05:10Z",
            "jobs" => BatchFixture.jobs("counts" => [BatchFixture.job_count("completed" => 1)],
                                        "snapshot" => BatchFixture.job_snapshot("at" => "2026-12-01T14:05:09Z"))
          )
          @store.ingest(BatchSchema.validate(recent), received_at: Time.utc(2026, 12, 1, 14, 5, 10))

          @store.purge(before_metrics: MINUTE_START + 180, before_traces: MINUTE_START + 180)

          rows = @store.job_counts(service: "pedidos", from: MINUTE_START, to: MINUTE_START + 600)
          assert_equal [[MINUTE_START + 300, 1]], rows.map { |row| [row["minute"], row["completed"]] }
          assert_equal Time.utc(2026, 12, 1, 14, 5, 9), @store.job_snapshot("pedidos")["at"]
        end

        def test_purge_drops_the_jobs_of_a_service_that_stopped
          ingest("jobs" => BatchFixture.jobs)

          @store.purge(before_metrics: MINUTE_START + 180, before_traces: MINUTE_START + 180)

          refute @store.jobs?("pedidos")
          assert_nil @store.job_snapshot("pedidos")
          assert_empty @store.job_slots("pedidos", since: MINUTE_START - 3600)
        end

        def test_purge_drops_only_what_is_older_than_each_cut_off
          ingest
          later = BatchFixture.batch(
            "from" => "2026-12-01T14:05:00Z", "to" => "2026-12-01T14:05:10Z", "errors" => [],
            "traces" => [BatchFixture.trace("trace_id" => hex_id(2), "started_at" => "2026-12-01T14:05:03Z")]
          )
          @store.ingest(BatchSchema.validate(later), received_at: Time.utc(2026, 12, 1, 14, 5, 10))

          @store.purge(before_metrics: MINUTE_START + 180, before_traces: MINUTE_START + 180)

          minutes = @store.series(service: "pedidos", from: MINUTE_START, to: MINUTE_START + 600).map do |row|
            row["minute"]
          end
          assert_equal [MINUTE_START + 300], minutes.uniq
          assert_equal [hex_id(2)], @store.traces("pedidos", limit: 10).map { |trace| trace["trace_id"] }
          assert_empty @store.errors("pedidos")
          assert_equal ["pedidos-7c9f-1"], @store.instances("pedidos").map { |info| info["instance"] }
        end
      end

      class SqlStorePostgresTest < Minitest::Test
        include StoreExamples

        def setup
          url = MonitorDatabase.postgres_url
          skip "set BOTO_MONITOR_TEST_POSTGRES_URL to run the store against Postgres" unless url

          @clock = FakeClock.new(NOW)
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
