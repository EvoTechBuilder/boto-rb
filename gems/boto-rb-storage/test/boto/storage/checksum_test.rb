# frozen_string_literal: true

require "test_helper"
require "digest"
require "stringio"

module Boto
  module Storage
    class ChecksumTest < Minitest::Test
      DATA = ("0123456789" * 20_480).freeze # 200 KiB

      # Records the size of every block read, so the test can prove the IO was read in chunks.
      class ReadSpy
        attr_reader :read_sizes

        def initialize(data)
          @io = StringIO.new(data)
          @read_sizes = []
        end

        def read(length)
          chunk = @io.read(length)
          @read_sizes << chunk.bytesize if chunk
          chunk
        end

        def rewind
          @io.rewind
        end
      end

      def test_returns_sha256_base64_of_the_content
        expected = "sha256-#{Digest::SHA256.base64digest(DATA)}"

        assert_equal expected, Checksum.of(StringIO.new(DATA))
      end

      def test_reads_in_blocks_no_bigger_than_chunk_size
        spy = ReadSpy.new(DATA)
        Checksum.of(spy)

        assert_operator spy.read_sizes.size, :>, 1
        assert(spy.read_sizes.all? { it <= Checksum::CHUNK_SIZE })
        assert_equal DATA.bytesize, spy.read_sizes.sum
      end

      def test_rewinds_before_and_after_reading
        io = StringIO.new(DATA)
        io.read(10)

        assert_equal "sha256-#{Digest::SHA256.base64digest(DATA)}", Checksum.of(io)
        assert_equal 0, io.pos
      end

      def test_works_with_io_that_cannot_rewind
        io = Struct.new(:source) { def read(length) = source.read(length) }.new(StringIO.new("abc"))

        assert_equal "sha256-#{Digest::SHA256.base64digest('abc')}", Checksum.of(io)
      end
    end
  end
end
