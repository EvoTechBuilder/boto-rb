# frozen_string_literal: true

require "test_helper"

module Boto
  class FormFileFilenameTest < Minitest::Test
    def test_keeps_only_the_last_segment_of_unix_and_windows_paths
      assert_equal "passwd", FormFile::Filename.sanitize("../../etc/passwd")
      assert_equal "a.png", FormFile::Filename.sanitize("C:\\x\\a.png")
    end

    def test_removes_control_bytes
      assert_equal "abcd.png", FormFile::Filename.sanitize("a\x00b\x1Fc\x7Fd.png")
    end

    def test_truncates_to_255_bytes_without_breaking_utf8
      result = FormFile::Filename.sanitize("é" * 200)

      assert_operator result.bytesize, :<=, 255
      assert_predicate result, :valid_encoding?
      assert_equal "é" * 127, result
    end

    def test_replaces_invalid_utf8_bytes
      assert_predicate FormFile::Filename.sanitize("a\xFF.png".b), :valid_encoding?
    end

    def test_empty_or_dot_names_fall_back_to_file
      assert_equal "file", FormFile::Filename.sanitize("")
      assert_equal "file", FormFile::Filename.sanitize(".")
      assert_equal "file", FormFile::Filename.sanitize("..")
      assert_equal "file", FormFile::Filename.sanitize(nil)
    end

    def test_returns_frozen_string
      assert_predicate FormFile::Filename.sanitize("a.png"), :frozen?
    end
  end
end
