# frozen_string_literal: true

require "test_helper"

module Boto
  class AttachmentTest < Minitest::Test
    VALID = {
      "service" => "s3", "key" => "avatars/1.png", "filename" => "1.png",
      "content_type" => "image/png", "size" => 2048, "checksum" => "sha256:abc"
    }.freeze

    def test_round_trips_through_to_h_with_string_keys
      attachment = Attachment.from_h(VALID)
      assert_equal VALID, attachment.to_h
      assert_equal attachment, Attachment.from_h(attachment.to_h)
    end

    def test_from_h_accepts_symbol_keys
      attachment = Attachment.from_h(VALID.transform_keys(&:to_sym))
      assert_equal "avatars/1.png", attachment.key
      assert_equal 2048, attachment.size
    end

    def test_to_h_is_frozen
      assert_predicate Attachment.from_h(VALID).to_h, :frozen?
    end

    def test_is_immutable_without_setters
      attachment = Attachment.from_h(VALID)
      assert_predicate attachment, :frozen?
      refute_respond_to attachment, :key=
      refute_respond_to attachment, :size=
    end

    def test_does_not_freeze_or_change_the_callers_strings
      key = +"avatars/1.png"
      attachment = Attachment.new(**VALID.transform_keys(&:to_sym), key:)
      refute_predicate key, :frozen?
      assert_predicate attachment.key, :frozen?
    end

    def test_missing_field_is_named
      error = assert_raises(ArgumentError) { Attachment.from_h(VALID.reject { |name, _| name == "checksum" }) }
      assert_equal "Boto::Attachment is missing checksum", error.message
    end

    def test_unknown_field_is_named
      error = assert_raises(ArgumentError) { Attachment.from_h(VALID.merge("owner" => "x")) }
      assert_equal "Boto::Attachment has an unknown field owner", error.message
    end

    def test_size_must_be_a_non_negative_integer
      assert_invalid_size "2048"
      assert_invalid_size(-1)
      assert_invalid_size(1.5)
    end

    def test_string_fields_must_be_non_empty_strings
      error = assert_raises(ArgumentError) { Attachment.from_h(VALID.merge("key" => "")) }
      assert_equal "Boto::Attachment key must be a non-empty String", error.message
      error = assert_raises(ArgumentError) { Attachment.from_h(VALID.merge("content_type" => :png)) }
      assert_equal "Boto::Attachment content_type must be a non-empty String", error.message
    end

    def test_from_h_refuses_something_that_is_not_a_hash
      error = assert_raises(ArgumentError) { Attachment.from_h("s3") }
      assert_equal "Boto::Attachment.from_h needs a Hash", error.message
    end

    def test_size_zero_is_valid
      assert_equal 0, Attachment.from_h(VALID.merge("size" => 0)).size
    end

    private

    def assert_invalid_size(size)
      error = assert_raises(ArgumentError) { Attachment.from_h(VALID.merge("size" => size)) }
      assert_equal "Boto::Attachment size must be an Integer >= 0", error.message
    end
  end
end
