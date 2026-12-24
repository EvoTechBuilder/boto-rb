# frozen_string_literal: true

require "test_helper"
require_relative "batch_fixture"
require_relative "store_examples"
require_relative "job_actions_examples"

module Boto
  module ManagementUi
    module Monitor
      class MemoryStoreTest < Minitest::Test
        include StoreExamples
        include JobActionsExamples

        def setup
          @clock = FakeClock.new(NOW)
          @store = MemoryStore.new(clock: @clock)
        end

        def test_n_plus_ones_older_than_the_window_are_dropped
          store = MemoryStore.new(window: 60, clock: @clock)
          store.ingest(BatchSchema.validate(BatchFixture.batch("n_plus_ones" => [BatchFixture.n_plus_one])),
                       received_at: NOW)

          @clock.now = NOW + 3600
          assert_empty store.n_plus_ones("pedidos")
        end

        def test_errors_are_capped_dropping_the_oldest
          store = MemoryStore.new(max_errors: 2, clock: @clock)
          %w[a b c].each { |name| store.ingest(batch_with_error(name), received_at: NOW) }

          assert_equal %w[b c], store.errors("pedidos").map { |error| error["fingerprint"] }
        end

        def test_traces_are_capped_keeping_the_newest_first
          store = MemoryStore.new(max_traces: 3, clock: @clock)
          batch = BatchFixture.batch("traces" => (1..5).map do |number|
            BatchFixture.trace("trace_id" => format("%032x", number))
          end)
          store.ingest(BatchSchema.validate(batch), received_at: NOW)

          assert_equal [5, 4, 3].map { |number| format("%032x", number) },
                       store.traces("pedidos", limit: 10).map { |trace| trace["trace_id"] }
        end

        def test_window_drops_what_is_older_than_it
          ingest
          @clock.now = NOW + 3601

          assert_empty series
          assert_empty @store.traces("pedidos", limit: 10)
          assert_empty @store.errors("pedidos")
          assert_empty @store.services
        end

        def test_browser_data_leaves_the_window_like_the_rest
          store = MemoryStore.new(window: 60, clock: @clock)
          store.ingest(BatchSchema.validate(BatchFixture.batch(
                                              "pages" => [BatchFixture.page], "browser_calls" => [BatchFixture.browser_call],
                                              "browser_errors" => [BatchFixture.browser_error]
                                            )), received_at: NOW)

          @clock.now = NOW + 3600
          assert_empty store.errors("pedidos", source: "browser")
          assert_empty store.series(service: "pedidos", from: MINUTE_START, to: MINUTE_START + 600)
        end

        def test_job_data_leaves_the_window_like_the_rest
          store = MemoryStore.new(window: 60, clock: @clock)
          store.ingest(BatchSchema.validate(BatchFixture.batch("jobs" => BatchFixture.jobs)), received_at: NOW)

          @clock.now = NOW + 3600
          assert_empty store.job_counts(service: "pedidos", from: MINUTE_START, to: MINUTE_START + 3600)
          assert_empty store.job_slots("pedidos", since: NOW - 3600)
          assert_nil store.job_snapshot("pedidos")
          refute store.jobs?("pedidos")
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

        def batch_with_error(fingerprint)
          BatchSchema.validate(BatchFixture.batch("errors" => [BatchFixture.error("fingerprint" => fingerprint)]))
        end
      end
    end
  end
end
