# frozen_string_literal: true

module Boto
  # File received in a multipart upload. Immutable; the bytes stay in the request's tempfile.
  class FormFile < Data.define(:filename, :content_type, :size, :tempfile)
    # part is the Hash Rack::Multipart builds for a file field; content_type is the type already sniffed.
    def self.from_rack(part, content_type:)
      new(
        filename: Filename.sanitize(part[:filename]),
        content_type:,
        size: part[:tempfile].size,
        tempfile: part[:tempfile]
      )
    end

    def path = tempfile.path

    def open
      tempfile.rewind
      block_given? ? yield(tempfile) : tempfile
    end

    def read
      open { |io| io.read.b }
    end
  end
end
