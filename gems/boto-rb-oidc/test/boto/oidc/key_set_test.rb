# frozen_string_literal: true

require "test_helper"
require_relative "../../support/jwks_fixtures"

class KeySetTest < Minitest::Test
  include JwksFixtures

  KID = "rsa-1"
  NEW_KID = "ec-1"
  INTERVAL = 60

  def setup
    @http = FakeHttp.new(jwks_reply(jwk(RSA_KEY, KID)))
    @clock = Clock.new(0)
    @keys = Boto::Oidc::KeySet.new(http: @http, jwks_uri: JWKS_URL, clock: @clock, refresh_interval: INTERVAL)
    @keys.refresh!
  end

  def test_known_kid_returns_a_key_that_verifies_the_token
    token = JWT.encode({ "sub" => "ana" }, RSA_KEY, "RS256", { kid: KID })

    claims, = JWT.decode(token, @keys.key(KID), true, algorithms: ["RS256"])

    assert_equal "ana", claims["sub"]
    assert_equal 1, @http.calls
  end

  def test_unknown_kid_refreshes_once_and_finds_the_new_key
    @http.reply = jwks_reply(jwk(RSA_KEY, KID), jwk(EC_KEY, NEW_KID))
    @clock.now += INTERVAL + 1

    assert_kind_of OpenSSL::PKey::EC, @keys.key(NEW_KID)
    assert_equal 2, @http.calls
  end

  def test_refresh_waits_for_the_interval_before_asking_again
    assert_nil @keys.key("missing")
    @clock.now += INTERVAL - 1
    assert_nil @keys.key("other")
    assert_equal 2, @http.calls

    @clock.now += 1
    assert_nil @keys.key("missing")
    assert_nil @keys.key("other")
    assert_equal 3, @http.calls
  end

  # The conformance suite's signing-key-rotation-just-before-signing: the key rotates a moment after the load.
  def test_a_key_rotated_right_after_the_load_is_found
    @http.reply = jwks_reply(jwk(EC_KEY, NEW_KID))

    assert_kind_of OpenSSL::PKey::EC, @keys.key(NEW_KID)
    assert_equal 2, @http.calls
  end

  def test_failed_refresh_keeps_the_keys_in_use
    @http.reply = jwks_reply(status: 503)
    @clock.now += INTERVAL

    assert_nil @keys.key(NEW_KID)
    assert_kind_of OpenSSL::PKey::RSA, @keys.key(KID)
    assert_equal 2, @http.calls
  end

  def test_malformed_jwks_keeps_the_keys_in_use
    @http.reply = Reply.new(status: 200, headers: {}, body: "not a jwks")
    @clock.now += INTERVAL

    assert_kind_of OpenSSL::PKey::RSA, @keys.key(KID)
    assert_nil @keys.key(NEW_KID)
  end

  def test_failed_attempt_is_not_retried_inside_the_interval
    @http.reply = jwks_reply(status: 500)
    @clock.now += INTERVAL
    @keys.key(NEW_KID)

    assert_nil @keys.key(NEW_KID)
    assert_equal 2, @http.calls
  end

  def test_concurrent_unknown_kids_share_one_fetch
    @http.reply = jwks_reply(jwk(RSA_KEY, KID), jwk(EC_KEY, NEW_KID))
    @http.delay = 0.01
    @clock.now += INTERVAL

    found = Sync { Array.new(5) { Async { @keys.key(NEW_KID) } }.map(&:wait) }

    assert(found.all?(OpenSSL::PKey::EC))
    assert_equal 2, @http.calls
  end

  def test_symmetric_and_non_signing_keys_are_ignored
    @http.reply = jwks_reply(
      jwk(RSA_KEY, "hmac", kty: "oct", k: "c2VjcmV0"),
      jwk(RSA_KEY, "enc-key", use: "enc"),
      jwk(RSA_KEY, "sig-key", use: "sig")
    )
    @clock.now += INTERVAL

    assert_nil @keys.key("hmac")
    assert_nil @keys.key("enc-key")
    assert_kind_of OpenSSL::PKey::RSA, @keys.key("sig-key")
  end

  def test_single_signing_key_is_the_single_key_with_or_without_kid
    assert_kind_of OpenSSL::PKey::RSA, @keys.single_key("RS256")

    @http.reply = jwks_reply(jwk(EC_KEY, NEW_KID).except("kid"))
    @keys.refresh!

    assert_kind_of OpenSSL::PKey::EC, @keys.single_key("ES256")
  end

  def test_reading_the_single_key_makes_no_request
    calls = @http.calls
    @keys.single_key("RS256")

    assert_equal calls, @http.calls
  end

  def test_several_signing_keys_of_one_family_have_no_single_key
    @http.reply = jwks_reply(jwk(RSA_KEY, KID), jwk(OpenSSL::PKey::RSA.generate(2048), "rsa-2").except("kid"))
    @keys.refresh!

    assert_nil @keys.single_key("RS256")
  end

  # The conformance suite's kid-absent-single-jwks: one key per family, none with kid, the token signed with RS256.
  def test_the_lone_key_of_each_family_is_the_single_key_of_its_algorithms
    @http.reply = jwks_reply(jwk(RSA_KEY, KID).except("kid"), jwk(EC_KEY, NEW_KID).except("kid"))
    @keys.refresh!

    assert_kind_of OpenSSL::PKey::RSA, @keys.single_key("PS256")
    assert_kind_of OpenSSL::PKey::EC, @keys.single_key("ES256")
    assert_nil @keys.single_key("ES384")
    assert_nil @keys.single_key("HS256")
  end

  def test_keys_that_do_not_sign_do_not_count_for_the_single_key
    @http.reply = jwks_reply(jwk(EC_KEY, "enc-key", use: "enc"), jwk(RSA_KEY, "sig-key").except("kid"))
    @keys.refresh!

    assert_kind_of OpenSSL::PKey::RSA, @keys.single_key("RS256")
  end
end
