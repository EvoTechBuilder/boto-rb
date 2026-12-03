# frozen_string_literal: true

require "test_helper"
require "stringio"

module Boto
  class FormFileSnifferTest < Minitest::Test
    FIXTURES = File.expand_path("../../../fixtures/form_file", __dir__)
    DOCX = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    FakeType = Data.define(:mime, :answer) do
      def match?(_io) = answer
    end

    def test_detects_known_formats_from_bytes
      assert_equal "image/png", detect(fixture("sample.png"), filename: "upload.dat")
      assert_equal "image/jpeg", detect(fixture("sample.jpg"), filename: "upload.dat")
      assert_equal "application/pdf", detect(fixture("sample.pdf"), filename: "upload.dat")
      assert_equal "application/zip", detect(fixture("sample.zip"), filename: "upload.dat")
      assert_equal DOCX, detect(fixture("sample.docx"), filename: "upload.dat")
    end

    def test_zip_keeps_its_type_when_name_claims_png
      assert_equal "application/zip", detect(fixture("sample.zip"), filename: "foto.png")
    end

    def test_docx_is_not_matched_as_plain_zip
      docx = detect(fixture("sample.docx"), filename: "a.docx")

      assert_equal DOCX, docx
      refute FormFile::Sniffer.match?(docx, ["application/zip"])
    end

    def test_csv_with_text_extension_is_accepted
      assert_equal "text/csv", detect(fixture("sample.csv"), filename: "a.csv")
    end

    def test_csv_with_null_byte_is_rejected
      csv = fixture("sample.csv").insert(3, "\0")

      assert_nil detect(csv, filename: "a.csv")
    end

    def test_random_binary_with_text_extension_is_rejected
      assert_nil detect(Random.new(7).bytes(256), filename: "a.csv")
    end

    def test_text_content_with_unknown_extension_is_rejected
      assert_nil detect(fixture("sample.csv"), filename: "a.bin")
    end

    def test_utf8_text_cut_inside_a_character_is_accepted
      text = ("é" * 5000).b

      assert_equal "text/csv", detect(text, filename: "a.csv")
    end

    def test_extra_type_wins_over_marcel
      custom = FakeType.new(mime: "application/x-custom", answer: true)

      assert_equal "application/x-custom", detect(fixture("sample.png"), filename: "a.png", extra_types: [custom])
    end

    def test_extra_type_that_does_not_match_falls_back_to_marcel
      custom = FakeType.new(mime: "application/x-custom", answer: false)

      assert_equal "image/png", detect(fixture("sample.png"), filename: "a.png", extra_types: [custom])
    end

    def test_rewinds_io_after_detect
      io = StringIO.new(fixture("sample.png"))
      FormFile::Sniffer.detect(io, filename: "a.png")

      assert_equal 0, io.pos
    end

    def test_match_by_equality_wildcard_and_nil
      assert FormFile::Sniffer.match?("image/png", ["image/png"])
      assert FormFile::Sniffer.match?("image/png", ["image/*"])
      refute FormFile::Sniffer.match?("image/png", ["text/*"])
      refute FormFile::Sniffer.match?(nil, ["image/*"])
    end

    private

    def fixture(name) = File.binread(File.join(FIXTURES, name))

    def detect(bytes, filename:, extra_types: [])
      FormFile::Sniffer.detect(StringIO.new(bytes), filename:, extra_types:)
    end
  end
end
