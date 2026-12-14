# frozen_string_literal: true

require "openssl"
require "rack/utils"
require "uri"

module Boto
  module Storage
    # Signs the URLs of the files the app serves itself (services without a signed_url). The project is one of
    # the signed parts, so a URL of one project does not verify in another that shares the secret.
    class SignedUrl
      DEFAULT_PATH = "/_boto/storage"
      DIGEST = "SHA256"
      SUBKEY_PURPOSE = :storage
      DISPOSITIONS = %w[attachment inline].freeze
      FIELDS = %w[expires disposition filename content_type signature].freeze
      DIGITS = /\A\d+\z/
      INVALID_DISPOSITION = "disposition must be :attachment or :inline, got %s"

      attr_reader :path

      def initialize(secret:, project:, path: DEFAULT_PATH, clock: Time)
        @key = Boto::Security::SecretKey.subkey(SUBKEY_PURPOSE, secret:)
        @project = project
        @path = path
        @clock = clock
      end

      # Lets a Handle use this object as its url_signer.
      def call(**options) = generate(**options)

      def generate(service_name:, key:, expires_in:, disposition:, filename:, content_type:, script_name: "")
        unless DISPOSITIONS.include?(disposition.to_s)
          raise ArgumentError, format(INVALID_DISPOSITION, disposition.inspect)
        end

        expires = @clock.now.to_i + expires_in
        values = [disposition.to_s, filename.to_s, content_type.to_s]
        signature = signature_for(service_name, key, expires, *values)
        query = URI.encode_www_form(FIELDS.zip([expires.to_s, *values, signature]))
        "#{script_name}#{@path}/#{service_name}/#{key}?#{query}"
      end

      # Returns { disposition:, filename:, content_type: } when the signature checks out and the URL has not
      # expired; nil otherwise, never an exception.
      def verify(service_name:, key:, params:)
        fields = read_fields(params)
        return unless fields

        expires, disposition, filename, content_type, signature = fields
        return unless fresh?(expires) && DISPOSITIONS.include?(disposition)
        expected = signature_for(service_name, key, expires, disposition, filename, content_type)
        return unless same_signature?(expected, signature)

        { disposition: disposition.to_sym, filename:, content_type: }
      end

      private

      def read_fields(params)
        return unless params.is_a?(Hash)

        values = FIELDS.map { |name| params[name] }
        return unless values.all?(String) && DIGITS.match?(values.first)

        [values.first.to_i, *values.drop(1)]
      end

      def fresh?(expires)
        @clock.now.to_i <= expires
      end

      def same_signature?(expected, given)
        Rack::Utils.secure_compare(expected, given)
      end

      def signature_for(service_name, key, expires, disposition, filename, content_type)
        parts = [@project, service_name, key, expires, disposition, filename, content_type]
        message = parts.map { |part| framed(part) }.join
        digest = OpenSSL::HMAC.digest(DIGEST, @key, message)
        [digest].pack("m0").tr("+/", "-_").delete("=")
      end

      # Length-prefixed, so two different lists of fields never make the same message, whatever bytes they hold.
      def framed(part)
        bytes = part.to_s.b
        "#{bytes.bytesize}:".b + bytes
      end
    end
  end
end
