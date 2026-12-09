# frozen_string_literal: true

require "openssl"
require "securerandom"

module Boto
  class Credentials
    # AES-256-GCM through OpenSSL. The format is versioned: boto1:<iv>:<tag>:<data>, base64 each.
    module Cipher
      PREFIX = "boto1"
      SEPARATOR = ":"
      ALGORITHM = "aes-256-gcm"
      IV_BYTES = 12
      TAG_BYTES = 16
      DECRYPT_MESSAGE = "credentials could not be decrypted: wrong key or corrupted file"

      def self.encrypt(plaintext, key_hex)
        cipher = OpenSSL::Cipher.new(ALGORITHM).encrypt
        cipher.key = key_bytes(key_hex)
        iv = SecureRandom.random_bytes(IV_BYTES)
        cipher.iv = iv
        data = cipher.update(plaintext) + cipher.final
        encode(iv, cipher.auth_tag(TAG_BYTES), data)
      end

      def self.decrypt(text, key_hex)
        iv, tag, data = unpack(text)
        cipher = OpenSSL::Cipher.new(ALGORITHM).decrypt
        cipher.key = key_bytes(key_hex)
        cipher.iv = iv
        cipher.auth_tag = tag
        (cipher.update(data) + cipher.final).force_encoding(Encoding::UTF_8)
      rescue OpenSSL::Cipher::CipherError, ArgumentError
        raise InvalidKey.new(DECRYPT_MESSAGE), cause: nil
      end

      def self.key_bytes(key_hex)
        raise InvalidKey, KeySource::INVALID_MESSAGE unless KeySource::KEY_PATTERN.match?(key_hex.to_s)

        [key_hex].pack("H*")
      end

      def self.encode(iv, tag, data)
        [PREFIX, *[iv, tag, data].map { |bytes| [bytes].pack("m0") }].join(SEPARATOR)
      end

      def self.unpack(text)
        prefix, *fields = text.to_s.split(SEPARATOR, -1)
        raise InvalidKey, DECRYPT_MESSAGE unless prefix == PREFIX && fields.size == 3

        iv, tag, data = fields.map { |field| field.unpack1("m0") }
        raise InvalidKey, DECRYPT_MESSAGE unless iv.bytesize == IV_BYTES && tag.bytesize == TAG_BYTES

        [iv, tag, data]
      rescue ArgumentError
        raise InvalidKey.new(DECRYPT_MESSAGE), cause: nil
      end

      private_class_method :key_bytes, :encode, :unpack
    end
  end
end
