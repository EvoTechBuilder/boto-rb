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

        def test_a_batch_without_n_plus_ones_is_valid_and_gets_none
          batch = BatchFixture.batch
          batch.delete("n_plus_ones")

          assert_equal [], BatchSchema.validate(batch)["n_plus_ones"]
          assert_equal [], BatchSchema.validate(BatchFixture.batch("n_plus_ones" => nil))["n_plus_ones"]
        end

        def test_n_plus_ones_are_capped_at_50
          assert_invalid(BatchFixture.batch("n_plus_ones" => Array.new(51) { BatchFixture.n_plus_one }))
          batch = BatchFixture.batch("n_plus_ones" => Array.new(50) { BatchFixture.n_plus_one })
          assert_equal 50, BatchSchema.validate(batch)["n_plus_ones"].size
        end

        def test_n_plus_one_needs_a_fingerprint_a_sql_and_counts
          assert_invalid(BatchFixture.batch("n_plus_ones" => [BatchFixture.n_plus_one("fingerprint" => nil)]))
          assert_invalid(BatchFixture.batch("n_plus_ones" => [BatchFixture.n_plus_one("sql" => "")]))
          assert_invalid(BatchFixture.batch("n_plus_ones" => [BatchFixture.n_plus_one("max_repeats" => -1)]))
          assert_invalid(BatchFixture.batch("n_plus_ones" => [BatchFixture.n_plus_one("count" => "3")]))
        end

        def test_n_plus_one_sql_and_fingerprint_have_limits
          assert_invalid(BatchFixture.batch("n_plus_ones" => [BatchFixture.n_plus_one("sql" => "s" * 1001)]))
          assert_invalid(BatchFixture.batch("n_plus_ones" => [BatchFixture.n_plus_one("fingerprint" => "f" * 1531)]))
          assert BatchSchema.validate(BatchFixture.batch("n_plus_ones" => [BatchFixture.n_plus_one(
            "sql" => "s" * 1000, "fingerprint" => "f" * 1530
          )]))
        end

        def test_span_id_is_16_hex_and_the_new_reasons_are_accepted
          assert_invalid(span_change("id" => "xyz"))
          span = BatchSchema.validate(BatchFixture.batch("traces" => [BatchFixture.trace(
            "spans" => [BatchFixture.trace["spans"].first.merge("kind" => "http", "id" => "b7ad6b7169203331")]
          )]))["traces"].first["spans"].first
          assert_equal "b7ad6b7169203331", span["id"]
          %w[parent n_plus_one].each do |reason|
            assert BatchSchema.validate(BatchFixture.batch("traces" => [BatchFixture.trace("reason" => reason)]))
          end
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("reason" => "x")]))
        end

        def test_trace_needs_an_id_a_duration_and_a_start
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("trace_id" => nil)]))
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("duration" => "0.6")]))
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("started_at" => "x")]))
        end

        def test_boto_version_and_start_are_kept
          result = BatchSchema.validate(BatchFixture.batch)

          assert_equal "0.27.0", result["boto"]
          assert_equal "2026-12-01T12:00:00Z", result["started_at"]
          assert_invalid(BatchFixture.batch("boto" => ""))
          assert_invalid(BatchFixture.batch("started_at" => "ontem"))
        end

        def test_service_and_instance_have_length_limits
          assert_invalid(BatchFixture.batch("service" => "a" * 129))
          assert_invalid(BatchFixture.batch("instance" => "i" * 129))
          assert_invalid(BatchFixture.batch("boto" => "v" * 33))
        end

        def test_route_labels_have_limits_and_status_range
          assert_invalid(batch_with_route("verb" => "V" * 17))
          assert_invalid(batch_with_route("route" => "/" * 513))
          assert_invalid(batch_with_route("status" => 99))
          assert_invalid(batch_with_route("status" => "200"))
          assert BatchSchema.validate(batch_with_route("route" => "/" * 512, "status" => 599))
        end

        def test_operation_labels_have_limits
          assert_invalid(BatchFixture.batch("operations" => [BatchFixture.operation("name" => "N" * 513)]))
          assert_invalid(BatchFixture.batch("operations" => [BatchFixture.operation("result" => "R" * 65)]))
        end

        def test_error_text_fields_have_limits
          assert_invalid(BatchFixture.batch("errors" => [BatchFixture.error("fingerprint" => "f" * 601)]))
          assert_invalid(BatchFixture.batch("errors" => [BatchFixture.error("message" => "m" * 1001)]))
          assert_invalid(BatchFixture.batch("errors" => [BatchFixture.error("class" => "C" * 257)]))
          assert_invalid(BatchFixture.batch("errors" => [BatchFixture.error("location" => "l" * 513)]))
          assert BatchSchema.validate(BatchFixture.batch("errors" => [BatchFixture.error("message" => "m" * 1000)]))
        end

        def test_error_trace_id_is_32_hex_or_null
          assert_invalid(BatchFixture.batch("errors" => [BatchFixture.error("trace_id" => "xyz")]))
          assert_invalid(BatchFixture.batch("errors" => [BatchFixture.error("trace_id" => "a" * 31)]))
          assert BatchSchema.validate(BatchFixture.batch("errors" => [BatchFixture.error("trace_id" => nil)]))
        end

        def test_error_backtrace_is_a_list_of_up_to_50_lines_of_512
          assert_invalid(BatchFixture.batch("errors" => [BatchFixture.error("backtrace" => "x")]))
          assert_invalid(BatchFixture.batch("errors" => [BatchFixture.error("backtrace" => ["x"] * 51)]))
          assert_invalid(BatchFixture.batch("errors" => [BatchFixture.error("backtrace" => ["x" * 513])]))
          assert BatchSchema.validate(BatchFixture.batch("errors" => [BatchFixture.error("backtrace" => ["x" * 512] * 50)]))
        end

        def test_trace_ids_are_hex_of_the_standard_length
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("trace_id" => "g" * 32)]))
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("trace_id" => "a" * 31)]))
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("parent_id" => "b" * 17)]))
          assert BatchSchema.validate(BatchFixture.batch("traces" => [BatchFixture.trace("parent_id" => nil)]))
        end

        def test_trace_reason_is_one_of_the_known_ones
          %w[sample error slow all].each do |reason|
            assert BatchSchema.validate(BatchFixture.batch("traces" => [BatchFixture.trace("reason" => reason)]))
          end
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("reason" => "random")]))
        end

        def test_trace_status_is_an_http_status_or_null
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("status" => 99)]))
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("status" => 600)]))
          assert BatchSchema.validate(BatchFixture.batch("traces" => [BatchFixture.trace("status" => nil)]))
        end

        def test_trace_text_fields_have_limits
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("verb" => "V" * 17)]))
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("path" => "/" * 513)]))
          assert BatchSchema.validate(BatchFixture.batch("traces" => [BatchFixture.trace("path" => "/" * 512)]))
        end

        def test_spans_are_capped_at_200_and_checked
          span = BatchFixture.trace["spans"].first
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("spans" => [span] * 201)]))
          assert_invalid(BatchFixture.batch("traces" => [BatchFixture.trace("spans" => ["x"])]))
          assert_invalid(span_change("kind" => "grpc"))
          assert_invalid(span_change("name" => "n" * 2001))
          assert_invalid(span_change("start" => -1))
          assert_invalid(span_change("duration" => "0.1"))
          assert BatchSchema.validate(BatchFixture.batch("traces" => [BatchFixture.trace("spans" => [span] * 200)]))
        end

        def test_memory_source_has_a_limit
          assert_invalid(BatchFixture.batch("runtime" => BatchFixture.runtime("memory_source" => "s" * 65)))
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

        def span_change(changes)
          span = BatchFixture.trace["spans"].first.merge(changes)
          BatchFixture.batch("traces" => [BatchFixture.trace("spans" => [span])])
        end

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
