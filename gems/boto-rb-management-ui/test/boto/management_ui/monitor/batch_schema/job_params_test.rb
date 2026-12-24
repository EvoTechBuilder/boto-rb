# frozen_string_literal: true

require "test_helper"

module Boto
  module ManagementUi
    module Monitor
      class BatchSchemaJobParamsTest < Minitest::Test
        P = BatchSchema::JobParams

        def test_json_values_are_kept
          params = { "name" => "ana", "count" => 3, "ratio" => 0.5, "ok" => true, "none" => nil,
                     "tags" => %w[a b] }

          assert_equal params, P.call(params)
        end

        def test_nested_hashes_and_lists_up_to_the_depth_are_kept
          assert_equal({ "a" => [{ "b" => 1 }] }, P.call({ "a" => [{ "b" => 1 }] }))
          assert_equal({ "x" => { "y" => [1] } }, P.call({ "x" => { "y" => [1] } }))
        end

        def test_nesting_past_the_depth_is_refused
          assert_invalid({ "a" => [{ "b" => [1] }] })
        end

        def test_text_up_to_the_cap_is_kept_and_longer_is_refused
          assert_equal "x" * 200, P.call({ "t" => "x" * 200 })["t"]
          assert_invalid({ "t" => "x" * 201 })
        end

        def test_a_key_must_be_text_of_up_to_the_cap
          assert_invalid({ "k" * 65 => 1 })
          assert_invalid({ "" => 1 })
          assert_invalid({ 1 => 1 })
        end

        def test_non_finite_numbers_are_refused
          assert_invalid({ "n" => Float::NAN })
          assert_invalid({ "n" => Float::INFINITY })
          assert_invalid({ "n" => [-Float::INFINITY] })
        end

        def test_values_that_are_not_json_are_refused
          assert_invalid({ "s" => :symbol })
          assert_invalid({ "o" => Object.new })
        end

        def test_too_many_entries_or_items_are_refused
          assert_invalid(Array.new(P::MAX_ENTRIES + 1) { |index| [format("k%02d", index), 1] }.to_h)
          assert_invalid({ "list" => Array.new(P::MAX_ENTRIES + 1, 1) })
        end

        def test_the_total_size_is_capped
          small = (1..P::MAX_ENTRIES).to_h { |index| [format("k%02d", index), "x" * 150] }
          large = (1..P::MAX_ENTRIES).to_h { |index| [format("k%02d", index), "x" * 200] }

          assert_equal small, P.call(small)
          assert_invalid(large)
        end

        def test_params_must_be_an_object
          assert_invalid([1, 2])
          assert_invalid("text")
          assert_invalid(nil)
        end

        private

        def assert_invalid(params)
          assert_raises(BatchSchema::Invalid) { P.call(params) }
        end
      end
    end
  end
end
