# frozen_string_literal: true

module Boto
  module MultipartBody
    # Wraps rack.input and raises PayloadTooLarge once more than max_size bytes have been read.
    class LimitedInput
      def initialize(io, max_size)
        @io = io
        @max_size = max_size
        @total = 0
      end

      # Without a length, reads at most one byte past the remaining budget, so an oversized body is never buffered whole.
      def read(length = nil, outbuf = nil)
        chunk = @io.read(length || @max_size - @total + 1, outbuf)
        count(chunk)
        chunk
      end

      def gets(*args)
        line = @io.gets(*args)
        count(line)
        line
      end

      def each
        return enum_for(:each) unless block_given?

        while (line = gets)
          yield line
        end
      end

      def rewind
        @total = 0
        @io.rewind
      end

      private

      def count(chunk)
        @total += chunk.bytesize if chunk
        raise Boto::Error::PayloadTooLarge if @total > @max_size
      end
    end
  end
end
