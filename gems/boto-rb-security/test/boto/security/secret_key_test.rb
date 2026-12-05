# frozen_string_literal: true

require "test_helper"

class SecuritySecretKeyTest < Minitest::Test
  SECRET = "0123456789abcdef0123456789abcdef-secret"

  def test_subkey_is_32_bytes
    assert_equal 32, Boto::Security::SecretKey.subkey(:snapshot, secret: SECRET).bytesize
  end

  def test_same_secret_and_purpose_give_the_same_key
    assert_equal Boto::Security::SecretKey.subkey(:snapshot, secret: SECRET),
                 Boto::Security::SecretKey.subkey(:snapshot, secret: SECRET)
  end

  def test_purposes_give_different_keys
    refute_equal Boto::Security::SecretKey.subkey(:snapshot, secret: SECRET),
                 Boto::Security::SecretKey.subkey(:sessions, secret: SECRET)
  end

  def test_short_or_empty_secret_raises
    assert_raises(ArgumentError) { Boto::Security::SecretKey.subkey(:snapshot, secret: "") }
    assert_raises(ArgumentError) { Boto::Security::SecretKey.subkey(:snapshot, secret: "x" * 31) }
  end

  def test_secret_comes_from_the_env_in_any_environment
    env = { "BOTO_SECRET_KEY" => SECRET }

    assert_equal SECRET, Boto::Security::SecretKey.secret(env: env, environment: "production")
    assert_equal SECRET, Boto::Security::SecretKey.secret(env: env, environment: "development")
  end

  def test_production_without_a_key_raises_with_the_generate_hint
    error = assert_raises(Boto::Security::SecretKey::Missing) do
      Boto::Security::SecretKey.secret(env: {}, environment: "production")
    end

    assert_includes error.message, "BOTO_SECRET_KEY is required outside development"
    assert_includes error.message, "ruby -rsecurerandom -e 'puts SecureRandom.hex(32)'"
  end

  def test_production_with_an_empty_key_raises
    assert_raises(Boto::Security::SecretKey::Missing) do
      Boto::Security::SecretKey.secret(env: { "BOTO_SECRET_KEY" => "" }, environment: "production")
    end
  end

  def test_development_without_a_key_uses_the_generated_secret
    secret = Boto::Security::SecretKey.secret(env: {}, environment: "development", generate: -> { SECRET })

    assert_equal SECRET, secret
  end

  def test_development_default_generator_gives_a_new_random_secret_each_call
    first = Boto::Security::SecretKey.secret(env: {}, environment: "development")
    second = Boto::Security::SecretKey.secret(env: {}, environment: "development")

    assert_match(/\A\h{64}\z/, first)
    refute_equal first, second
    assert_equal 32, Boto::Security::SecretKey.subkey(:snapshot, secret: first).bytesize
  end
end
