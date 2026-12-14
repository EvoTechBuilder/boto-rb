# frozen_string_literal: true

module Boto
  module Storage
    # What the app calls: stores files with keys, types and checksums, and reads them
    # back from the service recorded in each Attachment.
    class Handle
      DISPOSITIONS = %i[attachment inline].freeze
      MISSING_METADATA = "Handle#put needs filename: and content_type: for an IO"
      TYPE_MISMATCH = "declared content type %s does not match the detected %s"
      UNKNOWN_SERVICE = "storage service %s is not configured"
      INVALID_DISPOSITION = "disposition must be :attachment or :inline, got %s"
      NOT_CONFIGURED = "no signed URL: the service has no signed_url and no url_signer is set"

      # guard responds to check! and runs before each write or delete (see TransactionGuard).
      def initialize(service, lookup: nil, url_signer: nil, guard: nil)
        @service = service
        @lookup = lookup
        @url_signer = url_signer
        @guard = guard
      end

      # Accepts a Boto::FormFile, or any IO with filename: and content_type:.
      def put(source, filename: nil, content_type: nil, prefix: nil)
        @guard&.check!
        return store(source.tempfile, source.filename, source.content_type, prefix) if source.is_a?(Boto::FormFile)

        check_metadata!(source, filename, content_type)
        check_type!(source, filename, content_type)
        store(source, filename, content_type, prefix)
      end

      def open(attachment)
        io = service_for(attachment.service).open(Key.validate!(attachment.key))
        return io unless block_given?

        begin
          yield io
        ensure
          io.close
        end
      end

      def read(attachment)
        open(attachment) { |io| io.read.b }
      end

      def exist?(attachment)
        service_for(attachment.service).exist?(Key.validate!(attachment.key))
      end

      def delete(attachment)
        @guard&.check!
        service_for(attachment.service).delete(Key.validate!(attachment.key))
      end

      def url(attachment, expires_in: nil, disposition: :attachment)
        raise ArgumentError, format(INVALID_DISPOSITION, disposition.inspect) unless DISPOSITIONS.include?(disposition)

        service = service_for(attachment.service)
        key = Key.validate!(attachment.key)
        options = { expires_in: expires_in || service.url_expires_in, disposition:,
                    filename: attachment.filename, content_type: attachment.content_type }
        return service.signed_url(key, **options) if service.respond_to?(:signed_url)

        raise NotConfigured, NOT_CONFIGURED unless @url_signer

        @url_signer.call(service_name: service.name, key:, **options)
      end

      private

      def store(io, filename, content_type, prefix)
        key = Key.generate(prefix: join_prefix(prefix), content_type:)
        checksum = Checksum.of(io)
        @service.write(key, io, content_type:, checksum:)
        Boto::Attachment.new(service: @service.name, key:, filename:, content_type:, size: io.size, checksum:)
      end

      def check_metadata!(io, filename, content_type)
        return if filename && content_type && io.respond_to?(:size)

        raise ArgumentError, MISSING_METADATA
      end

      def check_type!(io, filename, declared)
        detected = detect(io, filename)
        return if detected == declared

        raise TypeMismatch, format(TYPE_MISMATCH, declared, detected)
      end

      def detect(io, filename)
        io.rewind
        Marcel::MimeType.for(io, name: filename)
      ensure
        io.rewind
      end

      def join_prefix(prefix)
        parts = [@service.prefix, prefix].compact.reject(&:empty?)
        parts.empty? ? nil : parts.join("/")
      end

      def service_for(name)
        return @service if name == @service.name

        @lookup&.call(name) || raise(UnknownService, format(UNKNOWN_SERVICE, name))
      end
    end
  end
end
