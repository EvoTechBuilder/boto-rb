# frozen_string_literal: true

require "test_helper"
require_relative "batch_fixture"

module Boto
  module Gateway
    module Monitor
      class MemoryStoreTest < Minitest::Test
        FakeClock = Struct.new(:now)

        NOW = Time.utc(2026, 12, 1, 14, 0, 10)
        MINUTE_START = Time.utc(2026, 12, 1, 14, 0, 0)

        def setup
          @clock = FakeClock.new(NOW)
          @store = MemoryStore.new(clock: @clock)
        end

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

        def test_errors_are_capped_dropping_the_oldest
          store = MemoryStore.new(max_errors: 2, clock: @clock)
          ["a", "b", "c"].each { |name| store.ingest(batch_with_error(name), received_at: NOW) }

          assert_equal %w[b c], store.errors("pedidos").map { |error| error["fingerprint"] }
        end

        def test_traces_are_capped_keeping_the_newest_first
          store = MemoryStore.new(max_traces: 3, clock: @clock)
          batch = BatchFixture.batch("traces" => %w[t1 t2 t3 t4 t5].map { |id| BatchFixture.trace("trace_id" => id) })
          store.ingest(BatchSchema.validate(batch), received_at: NOW)

          assert_equal %w[t5 t4 t3], store.traces("pedidos", limit: 10).map { |trace| trace["trace_id"] }
          assert_equal %w[t5 t4], store.traces("pedidos", limit: 2).map { |trace| trace["trace_id"] }
        end

        def test_window_drops_what_is_older_than_it
          ingest
          @clock.now = NOW + 3601

          assert_empty series
          assert_empty @store.traces("pedidos", limit: 10)
          assert_empty @store.errors("pedidos")
          assert_empty @store.services
        end

        def test_runtime_is_kept_per_instance
          ingest("instance" => "pedidos-1", "runtime" => BatchFixture.runtime("cpu" => 1.5))
          ingest("instance" => "pedidos-2", "runtime" => BatchFixture.runtime("cpu" => 2.5))
          ingest("instance" => "pedidos-1", "runtime" => BatchFixture.runtime("cpu" => 3.0))

          runtime = @store.runtime("pedidos")
          assert_equal %w[pedidos-1 pedidos-2], runtime.keys
          assert_equal 3.0, runtime["pedidos-1"]["cpu"]
          assert_equal 2.5, runtime["pedidos-2"]["cpu"]
        end

        def test_instances_and_services_follow_the_last_batch
          ingest("instance" => "pedidos-1")
          ingest("instance" => "pedidos-2", "in_flight" => 9)

          assert_equal ["pedidos"], @store.services
          assert_equal %w[pedidos-1 pedidos-2], @store.instances("pedidos").map { |info| info["instance"] }
          assert_equal 9, @store.instances("pedidos").last["in_flight"]
          assert_equal NOW, @store.instances("pedidos").first["last_seen"]
        end

        def test_concurrent_ingest_loses_nothing
          threads = Array.new(4) do |index|
            Thread.new do
              25.times { ingest("instance" => "pedidos-#{index}") }
            end
          end
          threads.each(&:join)

          assert_equal 100 * 120, series.find { |row| row["verb"] == "GET" }["count"]
        end

        private

        def ingest(changes = {})
          @store.ingest(BatchSchema.validate(BatchFixture.batch(changes)), received_at: NOW)
        end

        def series
          @store.series(service: "pedidos", from: MINUTE_START - 60, to: MINUTE_START + 120)
        end

        def batch_with_error(fingerprint)
          BatchFixture.batch("errors" => [BatchFixture.error("fingerprint" => fingerprint)])
        end
      end
    end
  end
end
