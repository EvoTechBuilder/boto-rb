# frozen_string_literal: true

module Boto
  class FormFile
    # Turns the client-declared upload name into a plain base name that is safe to store or log.
    module Filename
      MAX_BYTES = 255
      FALLBACK = "file"
      PATH_SEPARATOR = %r{[/\\]}
      CONTROL_CHARS = /[\x00-\x1F\x7F]/
      # Names that would point at the directory itself: "", "." and "..".
      UNNAMED = /\A\.{0,2}\z/

      def self.sanitize(name)
        base = truncate(basename(utf8(name)).gsub(CONTROL_CHARS, ""))
        (UNNAMED.match?(base) ? FALLBACK : base).freeze
      end

      def self.basename(name)
        name.split(PATH_SEPARATOR).last.to_s
      end

      def self.utf8(name)
        name.to_s.b.force_encoding(Encoding::UTF_8).scrub
      end

      # Cutting bytes can split a multibyte character; scrub drops that partial tail.
      def self.truncate(name)
        return name if name.bytesize <= MAX_BYTES

        name.byteslice(0, MAX_BYTES).scrub("")
      end
    end
  end
end
