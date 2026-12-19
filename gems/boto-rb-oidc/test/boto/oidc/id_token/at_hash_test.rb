# frozen_string_literal: true

require "test_helper"

# The hashes were computed with openssl outside this code: the left half of the digest, in base64url without padding.
class AtHashTest < Minitest::Test
  ACCESS_TOKEN = "SlAV32hkKG"
  SHA256_HASH = "rXH7QWVTZnXYCou_6Vdpfg"
  SHA384_HASH = "VIA58s_ekAohY5Wl9vIMJ_R_t_FV36t2"
  SHA512_HASH = "z0cYnONBc9TdhgRUdlJ3DO6ArL2M-v_70iPj9lnAlnQ"

  def test_the_hash_size_of_the_alg_picks_the_digest
    assert valid?(SHA256_HASH, "RS256")
    assert valid?(SHA384_HASH, "PS384")
    assert valid?(SHA512_HASH, "ES512")
  end

  def test_eddsa_uses_sha512
    assert valid?(SHA512_HASH, "EdDSA")
    refute valid?(SHA256_HASH, "EdDSA")
  end

  def test_a_hash_of_another_size_does_not_match
    refute valid?(SHA256_HASH, "RS384")
    refute valid?(SHA512_HASH, "RS256")
  end

  def test_another_access_token_does_not_match
    refute Boto::Oidc::IdToken::AtHash.valid?(SHA256_HASH, "outro-access-token", "RS256")
  end

  def test_padding_is_not_accepted
    refute valid?("#{SHA256_HASH}==", "RS256")
  end

  def test_an_alg_without_a_digest_does_not_match
    refute valid?(SHA256_HASH, "none")
  end

  def test_a_hash_that_is_not_a_string_does_not_match
    refute valid?(nil, "RS256")
    refute valid?(16, "RS256")
  end

  private

  def valid?(at_hash, alg)
    Boto::Oidc::IdToken::AtHash.valid?(at_hash, ACCESS_TOKEN, alg)
  end
end
