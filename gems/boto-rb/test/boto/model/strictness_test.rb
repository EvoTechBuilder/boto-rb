# frozen_string_literal: true

require "test_helper"
require "bigdecimal"
require "date"

module Boto
  class Model
    class StrictnessTest < Minitest::Test
      def test_accepts_exact_ruby_classes
        assert Strictness.accepts?(String, "a")
        assert Strictness.accepts?(Integer, 1)
        assert Strictness.accepts?(Float, 1.5)
        assert Strictness.accepts?(BigDecimal, BigDecimal("1.5"))
        assert Strictness.accepts?(Date, Date.today)
        assert Strictness.accepts?(Time, Time.now)
      end

      def test_refuses_values_that_would_need_conversion
        refute Strictness.accepts?(String, :a)
        refute Strictness.accepts?(Integer, "12")
        refute Strictness.accepts?(Integer, 12.0)
        refute Strictness.accepts?(Float, 1)
        refute Strictness.accepts?(BigDecimal, "12.5")
        refute Strictness.accepts?(Date, "2026-01-02")
        refute Strictness.accepts?(Time, "2026-01-02T00:00:00Z")
      end

      def test_uuid_must_be_canonical_lowercase
        assert Strictness.accepts?(Boto::Uuid, "0190f3a8-7c1d-7b2e-9f00-1a2b3c4d5e6f")
        refute Strictness.accepts?(Boto::Uuid, "0190F3A8-7C1D-7B2E-9F00-1A2B3C4D5E6F")
        refute Strictness.accepts?(Boto::Uuid, "0190f3a87c1d7b2e9f001a2b3c4d5e6f")
      end

      def test_json_accepts_hash_and_array
        assert Strictness.accepts?(Boto::Json, {})
        assert Strictness.accepts?(Boto::Json, [])
        refute Strictness.accepts?(Boto::Json, "{}")
      end

      def test_boolean_accepts_only_true_and_false
        assert Strictness.accepts?(Boto::Boolean, true)
        assert Strictness.accepts?(Boto::Boolean, false)
        refute Strictness.accepts?(Boto::Boolean, "true")
        refute Strictness.accepts?(Boto::Boolean, 1)
        refute Strictness.accepts?(Boto::Boolean, nil)
      end

      def test_attachment_accepts_only_an_attachment_instance
        attachment = Boto::Attachment.new(service: "s3", key: "a/1", filename: "a.pdf",
                                          content_type: "application/pdf", size: 10, checksum: "abc")
        assert Strictness.accepts?(Boto::Attachment, attachment)
        refute Strictness.accepts?(Boto::Attachment, attachment.to_h)
        assert_equal "must be a Boto::Attachment", Strictness::MESSAGES.fetch(Boto::Attachment)
      end

      def test_local_time_accepts_only_a_time
        assert Strictness.accepts?(Boto::LocalTime, Time.utc(2026, 12, 12, 13))
        refute Strictness.accepts?(Boto::LocalTime, "2026-12-12T10:00")
        assert_equal "must be a Time", Strictness::MESSAGES.fetch(Boto::LocalTime)
      end

      def test_every_scalar_type_has_a_message
        assert_equal Types::Scalar::DEFINITIONS.keys.sort_by(&:to_s), Strictness::MESSAGES.keys.sort_by(&:to_s)
      end
    end
  end
end
