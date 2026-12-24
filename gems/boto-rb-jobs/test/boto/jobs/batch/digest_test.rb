# frozen_string_literal: true

require "test_helper"
require "digest"

module Boto
  module Jobs
    module Batch
      class DigestTest < Minitest::Test
        def test_key_order_does_not_change_the_digest
          assert_equal Digest.call({ "a" => 1, "b" => 2 }), Digest.call({ "b" => 2, "a" => 1 })
        end

        def test_nested_key_order_does_not_change_the_digest
          assert_equal Digest.call({ "x" => { "a" => 1, "b" => [{ "c" => 1, "d" => 2 }] } }),
                       Digest.call({ "x" => { "b" => [{ "d" => 2, "c" => 1 }], "a" => 1 } })
        end

        def test_array_order_changes_the_digest
          refute_equal Digest.call({ "ids" => [1, 2] }), Digest.call({ "ids" => [2, 1] })
        end

        def test_values_change_the_digest
          refute_equal Digest.call({ "day" => "2026-12-24" }), Digest.call({ "day" => "2026-12-25" })
        end

        def test_empty_hash_has_a_digest
          assert_equal ::Digest::SHA256.hexdigest("{}"), Digest.call({})
        end

        def test_digest_is_sha256_hex_of_the_sorted_json
          assert_equal ::Digest::SHA256.hexdigest('{"a":1,"b":2}'), Digest.call({ b: 2, a: 1 })
        end
      end
    end
  end
end
