# frozen_string_literal: true

require "test_helper"

module Boto
  class UuidTest < Minitest::Test
    VALID = "123e4567-e89b-12d3-a456-426614174000"

    def test_coerce_accepts_canonical_form_and_lowercases_it
      assert_equal VALID, Uuid.coerce(VALID)
      assert_equal VALID, Uuid.coerce(VALID.upcase)
    end

    def test_coerce_rejects_other_shapes_and_types
      assert_nil Uuid.coerce("123e4567e89b12d3a456426614174000")
      assert_nil Uuid.coerce(" #{VALID}")
      assert_nil Uuid.coerce("#{VALID}\n")
      assert_nil Uuid.coerce("g23e4567-e89b-12d3-a456-426614174000")
      assert_nil Uuid.coerce(nil)
      assert_nil Uuid.coerce(123)
    end

    def test_valid_requires_lowercase_canonical_string
      assert Uuid.valid?(VALID)
      refute Uuid.valid?(VALID.upcase)
      refute Uuid.valid?("123e4567e89b12d3a456426614174000")
      refute Uuid.valid?(nil)
    end
  end
end
