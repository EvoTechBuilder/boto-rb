# frozen_string_literal: true

require "test_helper"
require_relative "../batch_fixture"

module Boto
  module ManagementUi
    module Monitor
      class BatchSchemaStreamsTest < Minitest::Test
        def test_streams_are_kept_per_route_with_their_counts
          streams = validate(BatchFixture.batch("streams" => BatchFixture.streams))["streams"]
          route = streams["routes"].first

          assert_equal 2, streams["open"]
          assert_equal "/ticks", route["route"]
          assert_equal [2, 1, 14], route.values_at("opened", "resumed", "events_sent")
          assert_equal({ "max_connections" => 0, "max_per_client" => 0, "draining" => 0, "pubsub" => 0 },
                       route["rejected"])
          assert_equal 1, route["closed"]["end"]
          assert_equal 15, route["duration"]["buckets"].size
        end

        def test_a_batch_without_streams_has_none
          assert_nil validate(BatchFixture.batch)["streams"]
          assert_nil validate(BatchFixture.batch("streams" => nil))["streams"]
        end

        def test_unknown_reasons_are_left_out
          batch = streams_with_route("rejected" => BatchFixture.stream_route["rejected"].merge("surprise" => 3))

          assert_equal %w[max_connections max_per_client draining pubsub],
                       validate(batch)["streams"]["routes"].first["rejected"].keys
        end

        def test_a_missing_reason_is_invalid
          rejected = BatchFixture.stream_route["rejected"].reject { |reason, _| reason == "draining" }

          assert_invalid(streams_with_route("rejected" => rejected))
        end

        def test_counts_must_be_non_negative_integers
          assert_invalid(streams_with_route("opened" => -1))
          assert_invalid(streams_with_route("opened" => "2"))
          assert_invalid(BatchFixture.batch("streams" => BatchFixture.streams("open" => 1.5)))
        end

        def test_streams_and_routes_must_have_the_expected_shape
          assert_invalid(BatchFixture.batch("streams" => []))
          assert_invalid(BatchFixture.batch("streams" => { "open" => 0 }))
          assert_invalid(streams_with_route("duration" => { "count" => 1, "sum" => 0.5, "buckets" => [1, 2] }))
        end

        def test_routes_are_capped
          routes = Array.new(BatchSchema::MAX_STREAM_ROUTES + 1) { BatchFixture.stream_route }

          assert_invalid(BatchFixture.batch("streams" => BatchFixture.streams("routes" => routes)))
        end

        private

        def validate(batch)
          BatchSchema.validate(batch)
        end

        def streams_with_route(changes)
          BatchFixture.batch("streams" => BatchFixture.streams("routes" => [BatchFixture.stream_route(changes)]))
        end

        def assert_invalid(batch)
          assert_raises(BatchSchema::Invalid) { validate(batch) }
        end
      end
    end
  end
end
