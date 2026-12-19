# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/jwks_fixtures"
require_relative "../../../support/provider_flow"

class FakeProviderTest < Minitest::Test
  include JwksFixtures

  ISSUER = Boto::Oidc::Testing::FakeProvider::ISSUER
  NOW = 1_000_000
  HMAC_ALGS = %w[HS256 HS384 HS512].freeze
  REFRESH_FORM = "grant_type=refresh_token&client_id=%s&client_secret=%s&refresh_token=%s"
  AT_HASH_BYTES = 16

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

  def test_omit_kids_publishes_one_key_without_kid
    @provider.omit_kids!
    keys = published_keys

    assert_equal 1, keys.size
    refute keys.first.key?("kid")
  end

  def test_omit_kids_publishes_two_keys_without_kid_after_a_rotation
    @provider.omit_kids!
    @provider.rotate_keys!(key: OpenSSL::PKey::RSA.new(2048))
    keys = published_keys

    assert_equal 2, keys.size
    assert(keys.none? { |jwk| jwk.key?("kid") })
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

  def test_next_id_token_can_add_extra_audience_and_authentication_claims
    @provider.next_id_token(aud: [ProviderFlow::CLIENT_ID, "outro"], acr: "urn:loa:2", amr: %w[pwd otp],
                            auth_time: NOW - 60, azp: ProviderFlow::CLIENT_ID)
    payload = decoded_payload(issue)

    assert_equal [ProviderFlow::CLIENT_ID, "outro"], payload["aud"]
    assert_equal ["urn:loa:2", %w[pwd otp], NOW - 60, ProviderFlow::CLIENT_ID],
                 [payload["acr"], payload["amr"], payload["auth_time"], payload["azp"]]
  end

  def test_next_id_token_can_leave_the_kid_out_of_the_header
    @provider.next_id_token(kid: nil)
    _payload, header = JWT.decode(issue, RSA_KEY.public_key, true, algorithms: ["RS256"], verify_expiration: false)

    refute header.key?("kid")
  end

  def test_next_id_token_signs_with_the_given_algorithm_and_kid
    @provider.next_id_token(alg: "HS256", key: "secret", kid: "other")
    _payload, header = JWT.decode(issue, "secret", true, algorithms: ["HS256"], verify_expiration: false)

    assert_equal "other", header["kid"]
  end

  def test_next_id_token_hmac_signs_with_the_client_secret_and_no_kid
    HMAC_ALGS.each do |alg|
      @provider.next_id_token_hmac(alg: alg)
      _payload, header = JWT.decode(issue, ProviderFlow::CLIENT_SECRET, true, algorithms: [alg],
                                                                              verify_expiration: false)

      assert_equal [alg, false], [header["alg"], header.key?("kid")]
    end
  end

  def test_next_id_token_at_hash_is_the_left_half_of_the_access_token_digest
    @provider.next_id_token_at_hash
    reply = issue_reply

    assert_equal expected_at_hash(reply["access_token"]), decoded_payload(reply["id_token"])["at_hash"]
  end

  def test_next_id_token_at_hash_can_be_wrong
    @provider.next_id_token_at_hash(correct: false)
    reply = issue_reply

    refute_equal expected_at_hash(reply["access_token"]), decoded_payload(reply["id_token"])["at_hash"]
  end

  def test_next_id_token_encrypted_is_five_dot_separated_parts
    @provider.next_id_token_encrypted

    assert_equal 5, issue_reply["id_token"].split(".").size
  end

  def test_userinfo_needs_a_bearer_token
    assert_equal 401, @mock.get("#{ISSUER}/userinfo").status

    reply = @mock.get("#{ISSUER}/userinfo", "HTTP_AUTHORIZATION" => "Bearer abc")

    assert_equal({ "sub" => "ana" }, JSON.parse(reply.body))
  end

  def test_userinfo_as_jwt_answers_a_signed_token_with_iss_aud_and_sub
    @provider.userinfo_as_jwt!
    reply = userinfo_reply
    payload, header = JWT.decode(reply.body, RSA_KEY.public_key, true, algorithms: ["RS256"])

    assert_equal "application/jwt", reply.headers["content-type"]
    assert_equal [ISSUER, ProviderFlow::CLIENT_ID, "ana", "key-1"],
                 [payload["iss"], payload["aud"], payload["sub"], header["kid"]]
  end

  def test_userinfo_as_jwt_takes_the_given_claims
    @provider.userinfo_as_jwt!(aud: "outro")

    assert_equal "outro", JWT.decode(userinfo_reply.body, RSA_KEY.public_key, true, algorithms: ["RS256"]).first["aud"]
  end

  def test_refresh_reply_carries_an_id_token_with_the_given_sub_and_auth_time
    refresh_token = issue_reply["refresh_token"]
    @provider.next_id_token(sub: "bia", auth_time: NOW - 30)
    reply = JSON.parse(refresh(refresh_token).body)
    payload = decoded_payload(reply.fetch("id_token"))

    assert_equal ["bia", NOW - 30], [payload["sub"], payload["auth_time"]]
  end

  def test_last_authorization_params_keep_the_query_received
    authorization_code("nonce-9")

    assert_equal [ProviderFlow::CLIENT_ID, "nonce-9"],
                 [@provider.last_authorization_params["client_id"], @provider.last_authorization_params["nonce"]]
  end

  def test_fail_next_authorize_redirects_with_the_error_and_the_state_and_no_code
    @provider.fail_next(:authorize, "login_required")
    query = URI.encode_www_form(response_type: "code", client_id: ProviderFlow::CLIENT_ID,
                                redirect_uri: ProviderFlow::REDIRECT_URI, state: "state-1", nonce: "nonce-1")
    location = @mock.get("#{ISSUER}/authorize?#{query}").headers["location"]
    params = Rack::Utils.parse_query(URI(location).query)

    assert_equal %w[login_required state-1], [params["error"], params["state"]]
    refute params.key?("code")
  end

  def test_oauth_endpoints_still_refuse_a_wrong_client
    reply = @mock.get("#{ISSUER}/authorize?response_type=code&client_id=other&redirect_uri=#{ProviderFlow::REDIRECT_URI}")

    assert_equal 400, reply.status
  end

  private

  def issue = ProviderFlow.issue_id_token(@provider, nonce: "nonce-1")

  def issue_reply = JSON.parse(ProviderFlow.token_reply(@provider, authorization_code("nonce-1")).body)

  def authorization_code(nonce) = ProviderFlow.authorization_code(@provider, nonce)

  def published_keys = JSON.parse(@mock.get("#{ISSUER}/jwks").body).fetch("keys")

  def userinfo_reply = @mock.get("#{ISSUER}/userinfo", "HTTP_AUTHORIZATION" => "Bearer abc")

  def refresh(refresh_token)
    form = format(REFRESH_FORM, ProviderFlow::CLIENT_ID, ProviderFlow::CLIENT_SECRET, refresh_token)
    @mock.post("#{ISSUER}/token", input: form, "CONTENT_TYPE" => ProviderFlow::FORM_TYPE)
  end

  # The left half of the SHA-256 of the access token, in base64url without padding.
  def expected_at_hash(access_token)
    JWT::Base64.url_encode(OpenSSL::Digest.digest("SHA256", access_token)[0, AT_HASH_BYTES])
  end

  def decoded_payload(id_token)
    JWT.decode(id_token, nil, false).first
  end
end
