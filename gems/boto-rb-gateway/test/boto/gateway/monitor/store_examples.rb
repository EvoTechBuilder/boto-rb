# frozen_string_literal: true

require_relative "batch_fixture"

module Boto
  module Gateway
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
          batch = BatchFixture.batch("traces" => (1..3).map { |number| BatchFixture.trace("trace_id" => hex_id(number)) })
          @store.ingest(BatchSchema.validate(batch), received_at: NOW)

          assert_equal [hex_id(3), hex_id(2), hex_id(1)], @store.traces("pedidos", limit: 10).map { |trace| trace["trace_id"] }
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

        private

        def runtime_series
          @store.runtime_series(service: "pedidos", from: MINUTE_START, to: MINUTE_START + 60)
        end

        def ingest(changes = {})
          @store.ingest(BatchSchema.validate(BatchFixture.batch(changes)), received_at: NOW)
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
