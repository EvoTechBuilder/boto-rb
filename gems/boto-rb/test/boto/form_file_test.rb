# frozen_string_literal: true

require "test_helper"
require "tempfile"

module Boto
  class FormFileTest < Minitest::Test
    BYTES = "binary\x00\xFFcontent".b

    def setup
      @tempfile = Tempfile.new(["upload", ".png"], binmode: true)
      @tempfile.write(BYTES)
      @tempfile.flush
      @part = { filename: "../../etc/passwd", type: "image/png", name: "avatar", tempfile: @tempfile, head: "" }
      @form = FormFile.from_rack(@part, content_type: "image/png")
    end

    def teardown
      @tempfile.close!
    end

    def test_from_rack_builds_form_file_from_part
      assert_equal "passwd", @form.filename
      assert_equal "image/png", @form.content_type
      assert_equal BYTES.bytesize, @form.size
      assert_same @tempfile, @form.tempfile
      assert_equal @tempfile.path, @form.path
    end

    def test_read_returns_whole_binary_content_even_after_partial_reads
      @tempfile.read(3)

      assert_equal BYTES, @form.read
      assert_equal Encoding::BINARY, @form.read.encoding
    end

    def test_open_with_block_rewinds_and_yields_the_io
      assert_equal "bina", @form.open { |io| io.read(4) }
      assert_equal BYTES, @form.open { |io| io.read }.b
    end

    def test_open_without_block_returns_rewound_io
      io = @form.open

      assert_same @tempfile, io
      assert_equal 0, io.pos
    end

    def test_form_file_is_frozen
      assert_predicate @form, :frozen?
    end
  end
end
