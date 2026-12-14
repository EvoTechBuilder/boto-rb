# frozen_string_literal: true

module Boto
  module Storage
    # SHA-256 of an IO, read in blocks so a large upload never sits whole in memory.
    class Checksum
      CHUNK_SIZE = 64 * 1024
      ALGORITHM = "SHA256"
      PREFIX = "sha256-"

      def self.of(io)
        rewind(io)
        digest = OpenSSL::Digest.new(ALGORITHM)
        while (chunk = io.read(CHUNK_SIZE))
          digest.update(chunk)
        end
        rewind(io)
        "#{PREFIX}#{digest.base64digest}"
      end

      def self.rewind(io)
        io.rewind if io.respond_to?(:rewind)
      end

      private_class_method :rewind
    end
  end
end
