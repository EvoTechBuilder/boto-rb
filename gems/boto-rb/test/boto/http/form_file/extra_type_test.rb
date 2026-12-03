# frozen_string_literal: true

require "test_helper"
require "stringio"

class FormFileExtraTypeTest < Minitest::Test
  RHX_MIME = "application/x-rh-export"

  def io(bytes) = StringIO.new(bytes.b)

  def signed(**options) = Boto::FormFile::ExtraType.new(mime: RHX_MIME, signature: "RHX1", **options)

  def test_matches_a_signature_at_the_start
    type = signed

    assert type.match?(io("RHX1 payload"))
    refute type.match?(io("XRHX1 payload"))
  end

  def test_matches_a_signature_after_the_offset
    type = signed(signature: "LGC", offset: 4)

    assert type.match?(io("0123LGC rest"))
    refute type.match?(io("LGC at start"))
  end

  def test_does_not_match_a_file_shorter_than_the_signature
    assert_equal false, signed.match?(io("RHX"))
    assert_equal false, signed.match?(io(""))
  end

  def test_check_decides_the_match
    type = Boto::FormFile::ExtraType.new(mime: "application/x-custom", check: ->(io) { io.read(4) == "CUST" })

    assert type.match?(io("CUST data"))
    refute type.match?(io("NOPE data"))
  end

  def test_check_only_counts_when_it_returns_true
    type = Boto::FormFile::ExtraType.new(mime: "application/x-custom", check: ->(_io) { "yes" })

    assert_equal false, type.match?(io("anything"))
  end

  def test_match_rewinds_the_io_before_reading
    type = signed
    file = io("RHX1 payload")
    file.read

    assert type.match?(file)
  end

  def test_check_gets_a_rewound_io
    type = Boto::FormFile::ExtraType.new(mime: "application/x-custom", check: ->(io) { io.read(4) == "CUST" })
    file = io("CUST data")
    file.read

    assert type.match?(file)
  end

  def test_extensions_default_to_a_frozen_empty_list
    type = signed

    assert_equal [], type.extensions
    assert_predicate type.extensions, :frozen?
  end

  def test_requires_exactly_one_of_signature_or_check
    assert_raises(ArgumentError) { Boto::FormFile::ExtraType.new(mime: RHX_MIME) }
    assert_raises(ArgumentError) { signed(check: ->(_io) { true }) }
  end

  def test_rejects_an_invalid_signature
    assert_raises(ArgumentError) { Boto::FormFile::ExtraType.new(mime: RHX_MIME, signature: "") }
    assert_raises(ArgumentError) { Boto::FormFile::ExtraType.new(mime: RHX_MIME, signature: 1) }
  end

  def test_rejects_a_check_that_cannot_be_called
    assert_raises(ArgumentError) { Boto::FormFile::ExtraType.new(mime: RHX_MIME, check: "CUST") }
  end

  def test_rejects_an_invalid_offset
    assert_raises(ArgumentError) { signed(offset: -1) }
    assert_raises(ArgumentError) { signed(offset: "4") }
  end

  def test_rejects_a_mime_that_is_not_type_subtype
    assert_raises(ArgumentError) { Boto::FormFile::ExtraType.new(mime: "rhx", signature: "RHX1") }
    assert_raises(ArgumentError) { Boto::FormFile::ExtraType.new(mime: "image/*", signature: "RHX1") }
  end
end
