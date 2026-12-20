# frozen_string_literal: true

require "test_helper"

class SecuritySessionCipherTest < Minitest::Test
  SECRET = "0123456789abcdef0123456789abcdef-secret"
  KEY = Boto::Security::SecretKey.subkey(:sessions, secret: SECRET)
  OTHER_KEY = Boto::Security::SecretKey.subkey(:sessions, secret: "another-secret-with-at-least-32-bytes")
  NAME = "_boto_session"
  DATA = { "user" => "ana", "cart" => [1, 2] }.freeze
  NOW = 1_800_000_000

  def cipher(key: KEY, name: NAME, clock: Struct.new(:now).new(Time.at(NOW)), expire_after: nil, max_age: nil)
    Boto::Security::SessionCipher.new(key: key, name: name, clock: clock, expire_after: expire_after, max_age: max_age)
  end

  def test_round_trip_gives_the_same_session_and_issued_at
    token = cipher.seal(DATA, issued_at: NOW)

    assert_equal [DATA, NOW, nil], cipher.unseal(token)
  end

  def test_value_sealed_without_issued_at_field_gives_nil_issued_at
    legacy = Boto::Security::SessionCipher.new(key: KEY, name: NAME, clock: Time)
    token = legacy.seal(DATA, issued_at: nil)

    assert_equal [DATA, nil, nil], cipher.unseal(token)
  end

  def test_each_seal_uses_a_new_iv
    refute_equal cipher.seal(DATA, issued_at: NOW), cipher.seal(DATA, issued_at: NOW)
  end

  def test_value_opens_only_under_its_cookie_name
    token = cipher(name: "_a").seal(DATA, issued_at: NOW)

    assert_nil cipher(name: "_b").unseal(token)
  end

  def test_value_from_another_key_is_empty
    token = cipher(key: OTHER_KEY).seal(DATA, issued_at: NOW)

    assert_nil cipher.unseal(token)
  end

  def test_tampered_value_is_rejected
    token = cipher.seal(DATA, issued_at: NOW)
    middle = token.length / 2
    tampered = token.dup
    tampered[middle] = tampered[middle] == "A" ? "B" : "A"

    assert_nil cipher.unseal(tampered)
  end

  def test_truncated_value_is_rejected
    token = cipher.seal(DATA, issued_at: NOW)

    assert_nil cipher.unseal(token[0, 20])
    assert_nil cipher.unseal(token[0, token.length - 6])
  end

  def test_garbage_and_empty_values_are_rejected
    assert_nil cipher.unseal("")
    assert_nil cipher.unseal("not base64 !!")
    assert_nil cipher.unseal("QUJD")
  end

  def test_value_that_is_not_a_session_hash_is_rejected
    payload = Boto::Security::SessionCipher.new(key: KEY, name: NAME, clock: Time)
    token = payload.seal("plain string", issued_at: NOW)

    assert_nil payload.unseal(token)
  end

  def test_expired_value_is_rejected_after_the_lifetime
    clock = Struct.new(:now).new(Time.at(NOW))
    token = cipher(clock: clock, expire_after: 10).seal(DATA, issued_at: NOW)

    clock.now = Time.at(NOW + 10)
    assert_equal [DATA, NOW, NOW + 10], cipher(clock: clock, expire_after: 10).unseal(token)

    clock.now = Time.at(NOW + 11)
    assert_nil cipher(clock: clock, expire_after: 10).unseal(token)
  end

  def test_value_past_max_age_is_rejected_and_within_it_is_kept
    clock = Struct.new(:now).new(Time.at(NOW))
    token = cipher(clock: clock, max_age: 60).seal(DATA, issued_at: NOW)

    clock.now = Time.at(NOW + 60)
    assert_equal [DATA, NOW, nil], cipher(clock: clock, max_age: 60).unseal(token)

    clock.now = Time.at(NOW + 61)
    assert_nil cipher(clock: clock, max_age: 60).unseal(token)
  end

  def test_value_without_issued_at_ignores_max_age
    clock = Struct.new(:now).new(Time.at(NOW))
    legacy = Boto::Security::SessionCipher.new(key: KEY, name: NAME, clock: clock)
    token = legacy.seal(DATA, issued_at: nil)

    clock.now = Time.at(NOW + 1_000_000)

    assert_equal [DATA, nil, nil], cipher(clock: clock, max_age: 60).unseal(token)
  end

  def test_value_without_lifetime_does_not_expire
    clock = Struct.new(:now).new(Time.at(NOW))
    token = cipher(clock: clock).seal(DATA, issued_at: NOW)

    clock.now = Time.at(NOW + (10 * 365 * 24 * 3600))

    assert_equal [DATA, NOW, nil], cipher(clock: clock).unseal(token)
  end

  def test_value_above_the_cookie_limit_raises
    big = { "blob" => "x" * 5000 }

    error = assert_raises(Boto::Security::SessionCipher::TooLarge) { cipher.seal(big, issued_at: NOW) }
    assert_includes error.message, "limit is 4096"
  end
end
