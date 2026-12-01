# frozen_string_literal: true

require "test_helper"
require_relative "batch_fixture"

module Boto
  module Gateway
    module Monitor
      class BatchSchemaTest < Minitest::Test
        def test_valid_batch_is_normalized
          result = BatchSchema.validate(BatchFixture.batch)

          assert_equal "pedidos", result["service"]
          assert_equal 1, result["version"]
          assert_equal 120, result["routes"].first["count"]
          assert_equal "/orders/:id", result["routes"].first["route"]
          assert_equal "Pedidos::Orders::Create", result["operations"].first["name"]
          assert_equal "cgroup", result["runtime"]["memory_source"]
        end

        def test_unknown_keys_are_ignored
          batch = BatchFixture.batch("extra" => 1)
          batch["routes"].first["unknown"] = "x"
          batch["runtime"]["unknown"] = "x"

          result = BatchSchema.validate(batch)

          refute result.key?("extra")
          refute result["routes"].first.key?("unknown")
          refute result["runtime"].key?("unknown")
        end

        def test_version_other_than_one_is_invalid
          assert_invalid(BatchFixture.batch("version" => 2))
          assert_invalid(BatchFixture.batch("version" => "1"))
        end

        def test_service_must_match_the_name_format
          ["Pedidos", "1pedidos", "pedidos-api", "", nil].each do |name|
            assert_invalid(BatchFixture.batch("service" => name))
          end
        end

        def test_instance_is_a_string_of_up_to_128_characters
          assert_invalid(BatchFixture.batch("instance" => ""))
          assert_invalid(BatchFixture.batch("instance" => "x" * 129))
          assert BatchSchema.validate(BatchFixture.batch("instance" => "x" * 128))
        end

        def test_process_and_in_flight_are_non_negative_integers
          assert_invalid(BatchFixture.batch("process" => "4211"))
          assert_invalid(BatchFixture.batch("process" => 4211.0))
          assert_invalid(BatchFixture.batch("in_flight" => -1))
        end

        def test_from_and_to_must_be_iso_8601
          assert_invalid(BatchFixture.batch("to" => "yesterday"))
          assert_invalid(BatchFixture.batch("from" => nil))
        end

        def test_route_counts_and_sums_are_checked
          assert_invalid(batch_with_route("count" => -1))
          assert_invalid(batch_with_route("count" => 1.5))
          assert_invalid(batch_with_route("sum" => "1.8"))
          assert_invalid(batch_with_route("sum" => -0.1))
        end

        def test_buckets_must_have_fifteen_counts
          assert_invalid(batch_with_route("buckets" => [0] * 14))
          assert_invalid(batch_with_route("buckets" => [0] * 14 + [-1]))
          assert_invalid(batch_with_route("buckets" => "nope"))
        end

        def test_route_labels_must_be_string_integer_or_null
          assert BatchSchema.validate(batch_with_route("route" => nil))
          assert_invalid(batch_with_route("verb" => ["GET"]))
        end

        def test_routes_and_operations_must_be_lists
          assert_invalid(BatchFixture.batch("routes" => nil))
          assert_invalid(BatchFixture.batch("operations" => {}))
        end

        def test_errors_are_capped_at_100
          assert_invalid(BatchFixture.batch("errors" => Array.new(101) { BatchFixture.error }))
          assert_equal 100, BatchSchema.validate(BatchFixture.batch("errors" => Array.new(100) { BatchFixture.error }))["errors"].size
        end

        def test_traces_are_capped_at_200
          assert_invalid(BatchFixture.batch("traces" => Array.new(201) { BatchFixture.trace }))
          assert_equal 200, BatchSchema.validate(BatchFixture.batch("traces" => Array.new(200) { BatchFixture.trace }))["traces"].size
        end

        def test_error_needs_a_fingerprint_a_count_and_times
          assert_invalid(BatchFixture.batch("errors" => [BatchFixture.error("fingerprint" => 1)]))
          assert_invalid(BatchFixture.batch("errors" => [BatchFixture.error("count" => -4)]))
          assert_invalid(BatchFixture.batch("errors" => [BatchFixture.error("last_at" => "ontem")]))
        end

        def test_trace_needs_an_id_a_duration_and_a_start
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("trace_id" => nil)]))
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("duration" => "0.6")]))
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("started_at" => "x")]))
        end

        def test_runtime_must_be_an_object_with_numbers_or_null
          assert_invalid(BatchFixture.batch("runtime" => nil))
          assert_invalid(BatchFixture.batch("runtime" => BatchFixture.runtime("cpu" => "6.8")))
          assert_invalid(BatchFixture.batch("runtime" => BatchFixture.runtime("pool" => "x")))

          result = BatchSchema.validate(BatchFixture.batch("runtime" => { "cpu" => nil }))
          assert_equal({ "cpu" => nil }, result["runtime"])
        end

        def test_runtime_fields_are_optional
          result = BatchSchema.validate(BatchFixture.batch("runtime" => {}))

          assert_equal({}, result["runtime"])
        end

        private

        def batch_with_route(changes)
          BatchFixture.batch("routes" => [BatchFixture.route(changes)])
        end

        def assert_invalid(batch)
          assert_raises(BatchSchema::Invalid) { BatchSchema.validate(batch) }
        end
      end
    end
  end
end
