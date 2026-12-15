# frozen_string_literal: true

require "marcel"

module Boto
  class FormFile
    # Finds the MIME type from the bytes. Client-declared type and name are never sent to Marcel.
    module Sniffer
      GENERIC_TYPE = "application/octet-stream"
      TEXT_SAMPLE_BYTES = 8192
      TEXT_TYPE = %r{\Atext/|\Aapplication/(json|xml)\z}
      MAX_CHAR_BYTES = 4
      CONTINUATION = "\x80".b

      def self.detect(io, filename:, extra_types: [])
        match_extra(io, extra_types) || sniff_bytes(io) || sniff_text(io, filename)
      ensure
        io.rewind
      end

      def self.match?(detected, patterns)
        return false if detected.nil?

        patterns.any? { |pattern| pattern == detected || wildcard?(pattern, detected) }
      end

      def self.match_extra(io, extra_types)
        found = extra_types.find do |type|
          io.rewind
          type.match?(io)
        end
        found&.mime
      end

      def self.sniff_bytes(io)
        io.rewind
        type = Marcel::MimeType.for(io)
        type unless type == GENERIC_TYPE
      end

      # Only reached when the bytes are unknown: a plain text file is accepted when its extension says so.
      def self.sniff_text(io, filename)
        type = Marcel::MimeType.for(extension: File.extname(filename.to_s))
        type if TEXT_TYPE.match?(type.to_s) && plain_text?(io)
      end

      def self.plain_text?(io)
        io.rewind
        sample = io.read(TEXT_SAMPLE_BYTES).to_s.b
        return false if sample.include?("\0")

        utf8_sample?(sample, complete: io.eof?)
      end

      # A sample cut at TEXT_SAMPLE_BYTES may end in the middle of a character; only that tail is tolerated.
      def self.utf8_sample?(sample, complete:)
        text = sample.dup.force_encoding(Encoding::UTF_8)
        return true if text.valid_encoding?
        return false if complete

        (1...MAX_CHAR_BYTES).any? do |cut|
          text.byteslice(0, text.bytesize - cut).valid_encoding? &&
            partial_char?(text.byteslice(-cut, cut).b)
        end
      end

      # A partial character becomes valid once the missing continuation bytes are appended.
      def self.partial_char?(tail)
        (1...MAX_CHAR_BYTES).any? do |missing|
          (tail + (CONTINUATION * missing)).force_encoding(Encoding::UTF_8).valid_encoding?
        end
      end

      def self.wildcard?(pattern, detected)
        pattern.end_with?("/*") && detected.start_with?(pattern.delete_suffix("*"))
      end
    end
  end
end
