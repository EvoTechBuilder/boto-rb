# frozen_string_literal: true

require_relative "batch_fixture"

module Boto
  module ManagementUi
    module Monitor
      # What every store must do the same way. A test class includes it and sets @store and @clock in setup.
      module StoreExamples
        FakeClock = Struct.new(:now)

        NOW = Time.utc(2026, 12, 1, 14, 0, 10)
        MINUTE_START = Time.utc(2026, 12, 1, 14, 0, 0)

        def test_series_of_instances_in_the_same_minute_are_summed
          ingest("instance" => "pedidos-1")
          ingest("instance" => "pedidos-2")

          rows = series
          assert_equal 1, rows.count { |row| row["verb"] == "GET" }
          route = rows.find { |row| row["verb"] == "GET" }
          assert_equal 240, route["count"]
          assert_in_delta 3.64, route["sum"]
          assert_equal [20, 80, 100, 30, 6, 2, 2, 0, 0, 0, 0, 0, 0, 0, 0], route["buckets"]
        end

        def test_different_minutes_are_kept_apart
          ingest("to" => "2026-12-01T14:00:10Z")
          ingest("to" => "2026-12-01T14:01:10Z", "instance" => "pedidos-2")

          rows = series.select { |row| row["verb"] == "GET" }
          assert_equal [MINUTE_START, MINUTE_START + 60], rows.map { |row| row["minute"] }
          assert_equal [120, 120], rows.map { |row| row["count"] }
        end

        def test_operations_are_kept_by_name_and_result
          ingest

          operation = series.find { |row| row["kind"] == "operations" }
          assert_equal "Pedidos::Orders::Create", operation["name"]
          assert_equal "success", operation["result"]
          assert_equal 30, operation["count"]
        end

        def test_route_series_keep_their_operation
          ingest("routes" => [BatchFixture.route("operation" => "PedidosShow")])

          route = series.find { |row| row["kind"] == "routes" }
          assert_equal "PedidosShow", route["operation"]
        end

        def test_series_range_excludes_the_end
          ingest

          assert_empty @store.series(service: "pedidos", from: MINUTE_START + 60, to: MINUTE_START + 120)
          assert_equal 2, @store.series(service: "pedidos", from: MINUTE_START, to: MINUTE_START + 60).size
        end

        def test_repeated_error_sums_and_keeps_first_at
          ingest
          ingest("instance" => "pedidos-2", "errors" => [BatchFixture.error(
            "count" => 3, "first_at" => "2026-12-01T14:00:06Z", "last_at" => "2026-12-01T14:00:09Z"
          )])

          error = @store.errors("pedidos").first
          assert_equal 1, @store.errors("pedidos").size
          assert_equal 7, error["count"]
          assert_equal "2026-12-01T13:50:00Z", error["first_at"]
          assert_equal "2026-12-01T14:00:09Z", error["last_at"]
        end

        def test_traces_come_newest_first_and_respect_the_limit
          batch = BatchFixture.batch("traces" => (1..3).map do |number|
            BatchFixture.trace("trace_id" => hex_id(number))
          end)
          @store.ingest(BatchSchema.validate(batch), received_at: NOW)

          assert_equal [hex_id(3), hex_id(2), hex_id(1)], @store.traces("pedidos", limit: 10).map { |trace|
            trace["trace_id"]
          }
          assert_equal [hex_id(3), hex_id(2)], @store.traces("pedidos", limit: 2).map { |trace| trace["trace_id"] }
        end

        def test_runtime_is_kept_per_instance
          ingest("instance" => "pedidos-1", "runtime" => BatchFixture.runtime("memory" => 100))
          ingest("instance" => "pedidos-2", "runtime" => BatchFixture.runtime("memory" => 250))
          ingest("instance" => "pedidos-1", "runtime" => BatchFixture.runtime("memory" => 300))

          runtime = @store.runtime("pedidos")
          assert_equal %w[pedidos-1 pedidos-2], runtime.keys
          assert_equal 300, runtime["pedidos-1"]["memory"]
          assert_equal 250, runtime["pedidos-2"]["memory"]
        end

        def test_instances_and_services_follow_the_last_batch
          ingest("instance" => "pedidos-1")
          ingest("instance" => "pedidos-2", "in_flight" => 9)

          assert_equal ["pedidos"], @store.services
          assert_equal %w[pedidos-1 pedidos-2], @store.instances("pedidos").map { |info| info["instance"] }
          assert_equal 9, @store.instances("pedidos").last["in_flight"]
          assert_equal NOW, @store.instances("pedidos").first["last_seen"]
          assert_equal Time.utc(2026, 12, 1, 12), @store.instances("pedidos").first["started_at"]
        end

        def test_runtime_series_keeps_one_row_per_process_and_minute
          ingest("instance" => "pedidos-1", "process" => 1)
          ingest("instance" => "pedidos-1", "process" => 2)
          ingest("instance" => "pedidos-1", "process" => 1, "runtime" => BatchFixture.runtime("cpu" => 9.0))

          rows = runtime_series
          assert_equal [1, 2], rows.map { |row| row["process"] }.sort
          assert_in_delta 6.8 + 9.0, rows.find { |row| row["process"] == 1 }["cpu"]
          assert_equal MINUTE_START, rows.first["minute"]
        end

        def test_runtime_sums_cpu_gc_and_dropped_of_a_minute_and_keeps_the_last_memory
          ingest("runtime" => BatchFixture.runtime("cpu" => 1.5, "gc_count" => 10, "dropped" => 1, "memory" => 100))
          ingest("runtime" => BatchFixture.runtime("cpu" => 2.0, "gc_count" => 31, "dropped" => 2, "memory" => 200))

          row = runtime_series.first
          assert_in_delta 3.5, row["cpu"]
          assert_equal [41, 3, 200], [row["gc_count"], row["dropped"], row["memory"]]
        end

        def test_trace_is_found_by_its_id
          ingest("traces" => [BatchFixture.trace("trace_id" => hex_id(7))])

          assert_equal hex_id(7), @store.trace("pedidos", hex_id(7))["trace_id"]
          assert_equal 2, @store.trace("pedidos", hex_id(7))["spans"].size
          assert_nil @store.trace("pedidos", hex_id(8))
        end

        def test_repeated_n_plus_one_sums_count_keeps_the_biggest_repeats_and_first_at
          ingest("n_plus_ones" => [BatchFixture.n_plus_one("count" => 2, "max_repeats" => 40)])
          ingest("instance" => "pedidos-2", "n_plus_ones" => [BatchFixture.n_plus_one(
            "count" => 3, "max_repeats" => 12, "first_at" => "2026-12-01T14:00:06Z",
            "last_at" => "2026-12-01T14:00:09Z", "trace_id" => hex_id(9)
          )])

          groups = @store.n_plus_ones("pedidos")
          assert_equal 1, groups.size
          assert_equal [5, 40], [groups.first["count"], groups.first["max_repeats"]]
          assert_equal "2026-12-01T13:50:00Z", groups.first["first_at"]
          assert_equal "2026-12-01T14:00:09Z", groups.first["last_at"]
          assert_equal hex_id(9), groups.first["trace_id"]
        end

        def test_n_plus_ones_are_kept_per_service
          ingest("n_plus_ones" => [BatchFixture.n_plus_one])

          fingerprints = @store.n_plus_ones("pedidos").map { |group| group["fingerprint"] }
          assert_equal [BatchFixture.n_plus_one["fingerprint"]], fingerprints
          assert_empty @store.n_plus_ones("catalogo")
        end

        def test_traces_by_id_finds_the_trace_in_every_service
          ingest("traces" => [BatchFixture.trace("trace_id" => hex_id(5))])
          ingest("service" => "catalogo", "instance" => "catalogo-1",
                 "traces" => [BatchFixture.trace("trace_id" => hex_id(5), "parent_id" => "b7ad6b7169203331")])

          found = @store.traces_by_id(hex_id(5))
          assert_equal %w[catalogo pedidos], found.map { |trace| trace["service"] }.sort
          assert_equal "b7ad6b7169203331", found.find { |trace| trace["service"] == "catalogo" }["parent_id"]
          assert_empty @store.traces_by_id(hex_id(6))
        end

        def test_pages_are_kept_by_route_and_metric_and_summed_within_the_minute
          ingest("pages" => [BatchFixture.page, BatchFixture.page("metric" => "INP", "count" => 5)])
          ingest("instance" => "pedidos-2", "pages" => [BatchFixture.page("count" => 20)])

          pages = series.select { |row| row["kind"] == "page" }
          lcp = pages.find { |row| row["metric"] == "LCP" }
          assert_equal 2, pages.size
          assert_equal ["/pedidos/:id", 100], [lcp["route"], lcp["count"]]
          assert_equal 5, pages.find { |row| row["metric"] == "INP" }["count"]
        end

        def test_browser_calls_are_kept_by_ref_operation_and_status
          ingest("browser_calls" => [BatchFixture.browser_call,
                                     BatchFixture.browser_call("status" => 500, "count" => 2)])

          calls = series.select { |row| row["kind"] == "browser_call" }.sort_by { |row| row["status"] }
          assert_equal [[200, 12], [500, 2]], calls.map { |row| [row["status"], row["count"]] }
          assert_equal %w[pedidos ordersShow], [calls.first["ref"], calls.first["operation"]]
        end

        def test_browser_errors_are_kept_apart_from_the_server_errors
          ingest("browser_errors" => [BatchFixture.browser_error])

          server = @store.errors("pedidos")
          browser = @store.errors("pedidos", source: "browser")
          assert_equal [BatchFixture.error["fingerprint"]], server.map { |error| error["fingerprint"] }
          assert_equal ["server"], server.map { |error| error["source"] }
          refute server.first.key?("browsers")
          assert_equal ["TypeError@app/orders.js:12"], browser.map { |error| error["fingerprint"] }
          assert_equal ["/pedidos/:id", { "Chrome 131" => 2, "Safari 18" => 1 }],
                       [browser.first["route"], browser.first["browsers"]]
        end

        def test_server_and_browser_errors_with_the_same_fingerprint_are_kept_apart
          ingest("browser_errors" => [BatchFixture.browser_error("fingerprint" => BatchFixture.error["fingerprint"])])

          assert_equal [4, 3], [@store.errors("pedidos").first["count"],
                                @store.errors("pedidos", source: "browser").first["count"]]
        end

        def test_browsers_of_a_browser_error_are_summed_across_batches
          ingest("browser_errors" => [BatchFixture.browser_error])
          ingest("instance" => "pedidos-2", "browser_errors" => [BatchFixture.browser_error(
            "count" => 4, "last_at" => "2026-12-01T14:00:09Z",
            "browsers" => { "Chrome 131" => 3, "Firefox 130" => 1 }
          )])

          errors = @store.errors("pedidos", source: "browser")
          assert_equal 1, errors.size
          assert_equal 7, errors.first["count"]
          assert_equal({ "Chrome 131" => 5, "Safari 18" => 1, "Firefox 130" => 1 }, errors.first["browsers"])
          assert_equal "2026-12-01T13:50:00Z", errors.first["first_at"]
        end

        private

        def runtime_series
          @store.runtime_series(service: "pedidos", from: MINUTE_START, to: MINUTE_START + 60)
        end

        def test_stream_routes_are_summed_across_instances_by_minute
          ingest("streams" => BatchFixture.streams)
          ingest("instance" => "pedidos-2", "process" => 4212, "streams" => BatchFixture.streams)

          rows = stream_rows
          assert_equal ["/ticks"], rows.map { |row| row["route"] }
          assert_equal [4, 28, 2], [rows.first["opened"], rows.first["events_sent"], rows.first["duration"]["count"]]
          assert_equal 2, rows.first["closed"]["end"]
          assert_in_delta 1.04, rows.first["duration"]["sum"]
          assert_equal [20, 80, 100, 30, 6, 2, 2, 0, 0, 0, 0, 0, 0, 0, 0], rows.first["duration"]["buckets"]
        end

        def test_stream_rows_of_other_minutes_are_kept_apart
          ingest("streams" => BatchFixture.streams)
          ingest("to" => "2026-12-01T14:01:10Z", "streams" => BatchFixture.streams)

          assert_equal [MINUTE_START, MINUTE_START + 60].map(&:to_i), stream_rows.map { |row| row["minute"].to_i }
        end

        def test_open_streams_are_the_last_batch_of_each_process
          ingest("streams" => BatchFixture.streams("open" => 3))
          ingest("streams" => BatchFixture.streams("open" => 1))
          ingest("instance" => "pedidos-2", "process" => 4212, "streams" => BatchFixture.streams("open" => 5))
          ingest("instance" => "pedidos-3")

          assert_equal 6, @store.instances("pedidos").sum { |info| info["streams_open"].to_i }
          assert_nil @store.instances("pedidos").find { |info| info["instance"] == "pedidos-3" }["streams_open"]
        end

        def ingest(changes = {})
          @store.ingest(BatchSchema.validate(BatchFixture.batch(changes)), received_at: NOW)
        end

        def stream_rows
          @store.streams(service: "pedidos", from: MINUTE_START - 60, to: MINUTE_START + 120)
        end

        def series
          @store.series(service: "pedidos", from: MINUTE_START - 60, to: MINUTE_START + 120)
        end

        def hex_id(number)
          format("%032x", number)
        end
      end
    end
  end
end
