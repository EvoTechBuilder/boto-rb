# frozen_string_literal: true

require "openssl"

module Boto
  module Web
    class Snapshot
      # Token: unpadded urlsafe base64 of the JSON, a dot, then base64 of its HMAC-SHA256.
      module Token
        SEPARATOR = "."
        DIGEST = "SHA256"
        # The padding unpack puts back, by how many characters the unpadded text is short of a multiple of 4.
        PADDING = ["", "=", "==", "==="].freeze

        def self.encode(json, signature) = "#{pack(json)}#{SEPARATOR}#{pack(signature)}"

        def self.sign(json, key) = OpenSSL::HMAC.digest(DIGEST, key, json)

        # Returns the JSON only when the signature matches; the signature is checked before anything is parsed.
        def self.verify(token, key)
          json_part, signature_part, extra = token.to_s.split(SEPARATOR, -1)
          raise Invalid, "malformed token" if extra || signature_part.nil?

          json = unpack(json_part)
          signature = unpack(signature_part)
          raise Invalid, "bad signature" unless Boto::Security::Secrets.equal?(signature, sign(json, key))

          json.force_encoding(Encoding::UTF_8)
        end

        # pack("m0") is strict base64 with no line breaks; the urlsafe form drops the padding. The changes go in place:
        # pack already returned a new string.
        def self.pack(bytes)
          text = [bytes].pack("m0")
          text.tr!("+/", "-_")
          text.delete!("=")
          text
        end

        def self.unpack(text)
          raise Invalid, "malformed token" unless text

          text.tr("-_", "+/").concat(PADDING[-text.size % 4]).unpack1("m0")
        rescue ArgumentError
          raise Invalid, "malformed token"
        end
      end
    end
  end
end
