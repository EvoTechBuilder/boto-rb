# frozen_string_literal: true

require "test_helper"

module Boto
  class JsonTest < Minitest::Test
    def test_coerce_accepts_hash_and_array
      assert_equal({ "a" => 1 }, Json.coerce({ "a" => 1 }))
      assert_equal [1, "x"], Json.coerce([1, "x"])
    end

    def test_coerce_rejects_scalars_and_strings
      assert_nil Json.coerce("{}")
      assert_nil Json.coerce(1)
      assert_nil Json.coerce(nil)
      assert_nil Json.coerce(true)
    end
  end
end
