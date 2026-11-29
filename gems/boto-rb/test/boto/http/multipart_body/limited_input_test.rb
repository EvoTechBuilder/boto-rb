# frozen_string_literal: true

require "test_helper"
require "stringio"

module Boto
  module MultipartBody
    class LimitedInputTest < Minitest::Test
      def limited(content, max_size) = LimitedInput.new(StringIO.new(content), max_size)

      def test_read_within_limit_returns_bytes
        assert_equal "abc", limited("abcdef", 10).read(3)
      end

      def test_read_past_limit_raises_payload_too_large
        input = limited("abcdef", 4)
        assert_raises(Boto::Error::PayloadTooLarge) { input.read(6) }
      end

      def test_read_without_length_reads_body_up_to_limit
        assert_equal "abcd", limited("abcd", 4).read
      end

      def test_read_without_length_past_limit_raises
        assert_raises(Boto::Error::PayloadTooLarge) { limited("abcdef", 4).read }
      end

      def test_rewind_resets_the_count
        input = limited("abcd", 4)
        input.read(4)
        input.rewind

        assert_equal "abcd", input.read(4)
      end

      def test_each_yields_lines_within_limit
        assert_equal ["ab\n", "cd\n"], limited("ab\ncd\n", 10).each.to_a
      end

      def test_each_past_limit_raises
        input = limited("ab\ncd\n", 4)
        assert_raises(Boto::Error::PayloadTooLarge) { input.each { nil } }
      end
    end
  end
end
