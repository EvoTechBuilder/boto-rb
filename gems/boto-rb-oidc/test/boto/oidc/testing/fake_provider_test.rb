# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/jwks_fixtures"
require_relative "../../../support/provider_flow"

class FakeProviderTest < Minitest::Test
  include JwksFixtures

  ISSUER = Boto::Oidc::Testing::FakeProvider::ISSUER
  NOW = 1_000_000

  def setup
    @clock = Clock.new(NOW)
    @provider = ProviderFlow.new_provider(clock: @clock, key: RSA_KEY)
    @mock = Rack::MockRequest.new(@provider)
  end

  def test_discovery_points_at_the_provider_endpoints
    document = JSON.parse(@mock.get("#{ISSUER}/.well-known/openid-configuration").body)

    assert_equal ISSUER, document["issuer"]
    assert_equal "#{ISSUER}/token", document["token_endpoint"]
    assert_equal "#{ISSUER}/jwks", document["jwks_uri"]
    assert_equal "#{ISSUER}/userinfo", document["userinfo_endpoint"]
    assert_equal "#{ISSUER}/logout", document["end_session_endpoint"]
  end

  def test_jwks_publishes_only_the_public_key
    jwk = JSON.parse(@mock.get("#{ISSUER}/jwks").body).fetch("keys").first

    assert_equal "key-1", jwk["kid"]
    refute jwk.key?("d")
  end

  def test_rotation_publishes_the_new_key_and_keeps_the_old_one
    @provider.rotate_keys!(key: OpenSSL::PKey::RSA.new(2048))
    kids = JSON.parse(@mock.get("#{ISSUER}/jwks").body).fetch("keys").map { |jwk| jwk["kid"] }

    assert_equal %w[key-1 key-2], kids
    assert_equal "key-2", @provider.signing_kid
  end

  def test_token_reply_carries_an_id_token_signed_with_the_current_key
    id_token = ProviderFlow.issue_id_token(@provider, nonce: "nonce-1")
    payload, header = JWT.decode(id_token, RSA_KEY.public_key, true, algorithms: ["RS256"], verify_expiration: false)

    assert_equal "key-1", header["kid"]
    assert_equal({ "iss" => ISSUER, "aud" => ProviderFlow::CLIENT_ID, "sub" => "ana", "nonce" => "nonce-1",
                   "iat" => NOW, "exp" => NOW + 300, "auth_time" => NOW },
                 payload)
  end

  def test_nonce_of_the_authorization_goes_into_the_id_token
    assert_equal "nonce-2", decoded_payload(ProviderFlow.issue_id_token(@provider, nonce: "nonce-2"))["nonce"]
  end

  def test_next_id_token_changes_only_the_next_token
    @provider.next_id_token(nonce: "outro", hd: "loja.com")
    wrong = decoded_payload(issue)
    right = decoded_payload(issue)

    assert_equal ["outro", "loja.com"], [wrong["nonce"], wrong["hd"]]
    assert_equal ["nonce-1", nil], [right["nonce"], right["hd"]]
  end

  def test_next_id_token_can_remove_a_claim
    @provider.next_id_token(auth_time: nil)

    refute decoded_payload(issue).key?("auth_time")
  end

  def test_next_id_token_signs_with_the_given_algorithm_and_kid
    @provider.next_id_token(alg: "HS256", key: "secret", kid: "other")
    _payload, header = JWT.decode(issue, "secret", true, algorithms: ["HS256"], verify_expiration: false)

    assert_equal "other", header["kid"]
  end

  def test_userinfo_needs_a_bearer_token
    assert_equal 401, @mock.get("#{ISSUER}/userinfo").status

    reply = @mock.get("#{ISSUER}/userinfo", "HTTP_AUTHORIZATION" => "Bearer abc")

    assert_equal({ "sub" => "ana" }, JSON.parse(reply.body))
  end

  def test_oauth_endpoints_still_refuse_a_wrong_client
    reply = @mock.get("#{ISSUER}/authorize?response_type=code&client_id=other&redirect_uri=#{ProviderFlow::REDIRECT_URI}")

    assert_equal 400, reply.status
  end

  private

  def issue = ProviderFlow.issue_id_token(@provider, nonce: "nonce-1")

  def decoded_payload(id_token)
    JWT.decode(id_token, nil, false).first
  end
end
