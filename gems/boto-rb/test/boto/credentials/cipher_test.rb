# frozen_string_literal: true

require "test_helper"

module Boto
  class CredentialsCipherTest < Minitest::Test
    KEY = "a" * 64
    OTHER_KEY = "b" * 64

    def test_round_trip_keeps_utf8_text
      text = "senha: ação 🐬"

      assert_equal text, Credentials::Cipher.decrypt(Credentials::Cipher.encrypt(text, KEY), KEY)
    end

    def test_each_encryption_gets_a_new_iv
      first = Credentials::Cipher.encrypt("same", KEY)
      second = Credentials::Cipher.encrypt("same", KEY)

      refute_equal first, second
      assert_match(/\Aboto1:/, first)
    end

    def test_wrong_key_raises_invalid_key_without_the_openssl_cause
      text = Credentials::Cipher.encrypt("segredo", KEY)

      error = assert_raises(Credentials::InvalidKey) { Credentials::Cipher.decrypt(text, OTHER_KEY) }
      assert_equal Credentials::Cipher::DECRYPT_MESSAGE, error.message
      assert_nil error.cause
    end

    def test_tampered_data_raises_invalid_key
      text = Credentials::Cipher.encrypt("segredo", KEY)
      prefix, iv, tag, data = text.split(":")
      flipped = data[0] == "A" ? "B#{data[1..]}" : "A#{data[1..]}"

      assert_raises(Credentials::InvalidKey) do
        Credentials::Cipher.decrypt([prefix, iv, tag, flipped].join(":"), KEY)
      end
    end

    def test_unknown_prefix_raises_invalid_key
      text = Credentials::Cipher.encrypt("segredo", KEY).sub("boto1:", "boto9:")

      assert_raises(Credentials::InvalidKey) { Credentials::Cipher.decrypt(text, KEY) }
    end

    def test_malformed_base64_raises_invalid_key
      assert_raises(Credentials::InvalidKey) { Credentials::Cipher.decrypt("boto1:!!:!!:!!", KEY) }
    end

    def test_invalid_key_format_raises_invalid_key
      text = Credentials::Cipher.encrypt("segredo", KEY)

      error = assert_raises(Credentials::InvalidKey) { Credentials::Cipher.decrypt(text, "curta") }
      assert_equal "master key must be 64 hex characters", error.message
      assert_raises(Credentials::InvalidKey) { Credentials::Cipher.encrypt("segredo", "z" * 64) }
    end

    def test_error_message_never_carries_the_plaintext
      text = Credentials::Cipher.encrypt("s3cret-value", KEY)

      error = assert_raises(Credentials::InvalidKey) { Credentials::Cipher.decrypt(text, OTHER_KEY) }
      refute_includes error.message, "s3cret-value"
    end
  end
end
