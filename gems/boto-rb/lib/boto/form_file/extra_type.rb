# frozen_string_literal: true

module Boto
  class FormFile
    # A file type that Marcel does not know, declared with `app.file_type` in config/app.rb.
    # Matched by a signature (bytes at an offset) or by a check that receives the IO.
    class ExtraType < Data.define(:mime, :signature, :offset, :check, :extensions)
      MIME_PATTERN = %r{\A[\w.+-]+/[\w.+-]+\z}
      ONE_OF_MESSAGE = "file_type %<mime>s: pass exactly one of signature: or check:"
      SIGNATURE_MESSAGE = "file_type %<mime>s: signature must be a non-empty String"
      CHECK_MESSAGE = "file_type %<mime>s: check must respond to call"
      OFFSET_MESSAGE = "file_type %<mime>s: offset must be an Integer >= 0"
      MIME_MESSAGE = "file_type %<mime>s: mime must look like type/subtype (no wildcard)"

      def initialize(mime:, signature: nil, offset: 0, check: nil, extensions: [])
        self.class.check_declaration!(mime, signature: signature, offset: offset, check: check)
        super(mime: mime, signature: signature&.dup&.freeze, offset: offset, check: check,
              extensions: extensions.dup.freeze)
      end

      def self.check_declaration!(mime, signature:, offset:, check:)
        raise ArgumentError, format(ONE_OF_MESSAGE, mime: mime) unless [signature, check].count(&:nil?) == 1
        raise ArgumentError, format(SIGNATURE_MESSAGE, mime: mime) unless signature.nil? || valid_signature?(signature)
        raise ArgumentError, format(CHECK_MESSAGE, mime: mime) unless check.nil? || check.respond_to?(:call)
        raise ArgumentError, format(OFFSET_MESSAGE, mime: mime) unless offset.is_a?(Integer) && offset >= 0
        raise ArgumentError, format(MIME_MESSAGE, mime: mime) unless MIME_PATTERN.match?(mime.to_s)
      end

      def self.valid_signature?(signature)
        signature.is_a?(String) && !signature.empty?
      end
      private_class_method :valid_signature?

      def match?(io)
        io.rewind
        check ? check.call(io) == true : signature_at?(io)
      end

      private

      def signature_at?(io)
        io.seek(offset)
        io.read(signature.bytesize).to_s.b == signature.b
      end
    end
  end
end
