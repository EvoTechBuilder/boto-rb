# frozen_string_literal: true

require "json"
require "openssl"

module Boto
  module Security
    # Seals a session Hash with AES-256-GCM. The cookie name is the auth data, so a value never opens under another name.
    class SessionCipher
      class TooLarge < StandardError; end

      ALGORITHM = "aes-256-gcm"
      IV_BYTES = 12
      TAG_BYTES = 16
      MAX_BYTES = 4096
      STANDARD_BASE64 = "+/"
      URLSAFE_BASE64 = "-_"

      def initialize(key:, name:, clock: Time, expire_after: nil, max_age: nil)
        @key = key
        @name = name
        @clock = clock
        @expire_after = expire_after
        @max_age = max_age
      end

      def seal(data, issued_at:)
        cipher = OpenSSL::Cipher.new(ALGORITHM).encrypt
        cipher.key = @key
        iv = cipher.random_iv
        cipher.auth_data = @name
        body = cipher.update(JSON.generate("d" => data, "x" => expires_at, "i" => issued_at)) + cipher.final
        token = encode(iv + cipher.auth_tag + body)
        if token.bytesize > MAX_BYTES
          raise TooLarge,
                "session cookie has #{token.bytesize} bytes; the limit is #{MAX_BYTES}"
        end

        token
      end

      # Returns [session Hash, issued_at, expires_at], or nil when the value is forged, from another key, expired or past max_age.
      # issued_at is nil for a value sealed before the "i" field existed; expires_at is nil without expire_after.
      def unseal(token)
        payload = decrypt(token)
        return unless payload.is_a?(Hash) && payload["d"].is_a?(Hash)
        return if expired?(payload["x"])

        issued_at = payload["i"]
        return if past_max_age?(issued_at)

        [payload["d"], issued_at, payload["x"]]
      end

      private

      def expires_at = @expire_after && (@clock.now.to_i + @expire_after)

      def expired?(expires_at) = !expires_at.nil? && @clock.now.to_i > expires_at

      def past_max_age?(issued_at) = !@max_age.nil? && !issued_at.nil? && issued_at + @max_age < @clock.now.to_i

      def encode(raw) = [raw].pack("m0").tr(STANDARD_BASE64, URLSAFE_BASE64)

      def decrypt(token)
        raw = token.tr(URLSAFE_BASE64, STANDARD_BASE64).unpack1("m0")
        return if raw.bytesize <= IV_BYTES + TAG_BYTES

        open_payload(raw)
      rescue ArgumentError, OpenSSL::Cipher::CipherError, JSON::ParserError
        nil
      end

      def open_payload(raw)
        iv, tag, body = raw.unpack("a#{IV_BYTES}a#{TAG_BYTES}a*")
        decipher = OpenSSL::Cipher.new(ALGORITHM).decrypt
        decipher.key = @key
        decipher.iv = iv
        decipher.auth_tag = tag
        decipher.auth_data = @name
        JSON.parse(decipher.update(body) + decipher.final)
      end
    end
  end
end
