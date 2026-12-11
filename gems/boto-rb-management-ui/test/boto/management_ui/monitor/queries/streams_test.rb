# frozen_string_literal: true

require "test_helper"
require_relative "../batch_fixture"
require_relative "../store_examples"

module Boto
  module ManagementUi
    module Monitor
      class QueriesStreamsTest < Minitest::Test
        # 20 streams that all lasted between 2.5 and 5 seconds: the p95 is interpolated inside that bucket.
        SLOW_BUCKETS = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 20, 0, 0, 0].freeze

        def setup
          @clock = StoreExamples::FakeClock.new(StoreExamples::NOW)
          @store = MemoryStore.new(clock: @clock)
          @queries = Queries.new(store: @store, clock: @clock)
        end

        def test_open_streams_sum_the_last_batch_of_each_live_process
          ingest("streams" => BatchFixture.streams("open" => 2))
          ingest("instance" => "pedidos-2", "process" => 4212, "streams" => BatchFixture.streams("open" => 3))

          assert_equal 5, streams_of("pedidos")["open"]
        end

        # The solution's "in progress" card shows them beside the requests, which end in milliseconds.
        def test_open_streams_of_every_service_sum_into_the_solution
          ingest("streams" => BatchFixture.streams("open" => 2))
          ingest("service" => "catalogo", "instance" => "catalogo-1", "streams" => BatchFixture.streams("open" => 3))

          assert_equal 5, @queries.solution(period: "1h")["streams_open"]
        end

        def test_routes_sum_their_reasons_and_give_the_duration_quantiles
          2.times { |index| ingest("instance" => "pedidos-#{index}", "streams" => slow_streams) }

          route = streams_of("pedidos")["routes"].first
          assert_equal "/ticks", route["route"]
          assert_equal 4, route["rejected"]["draining"]
          assert_equal 40, route["duration"]["count"]
          assert_in_delta 4.875, route["duration"]["p95"], 0.001
        end

        def test_routes_with_streams_are_flagged_in_the_route_list
          ingest("routes" => [BatchFixture.route, BatchFixture.route("route" => "/ticks")],
                 "streams" => BatchFixture.streams)

          flags = @queries.routes(service: "pedidos", period: "1h")["routes"].to_h do |route|
            [route["route"], route["streams"]]
          end
          assert_equal({ "/orders/:id" => false, "/ticks" => true }, flags)
        end

        private

        def ingest(changes)
          @store.ingest(BatchSchema.validate(BatchFixture.batch(changes)), received_at: StoreExamples::NOW)
        end

        def streams_of(service)
          @queries.streams(service: service, period: "1h")
        end

        def slow_streams
          BatchFixture.streams("routes" => [BatchFixture.stream_route(
            "rejected" => { "max_connections" => 0, "max_per_client" => 0, "draining" => 2, "pubsub" => 0 },
            "duration" => { "count" => 20, "sum" => 80.0, "buckets" => SLOW_BUCKETS }
          )])
        end
      end
    end
  end
end
