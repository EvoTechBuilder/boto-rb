# frozen_string_literal: true

require "stringio"

module Boto
  module Storage
    # Keeps the bytes in this process. For tests only: nothing is persisted.
    class MemoryService < Service
      NOT_FOUND = "storage key not found: %s"

      def initialize(**options)
        super
        @files = {}
      end

      def write(key, io, content_type:, checksum:)
        @files[key] = io.read.b.freeze
      end

      def open(key)
        StringIO.new(fetch(key))
      end

      def exist?(key)
        @files.key?(key)
      end

      def delete(key)
        @files.delete(key)
        true
      end

      def clear
        @files.clear
      end

      def signed_url(key, **_options)
        "memory://#{key}"
      end

      private

      def fetch(key)
        @files.fetch(key) { raise NotFound, format(NOT_FOUND, key) }
      end
    end
  end
end
