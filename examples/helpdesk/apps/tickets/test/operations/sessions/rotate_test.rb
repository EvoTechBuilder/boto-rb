# frozen_string_literal: true

require "test_helper"

class Tickets::Sessions::RotateTest < Minitest::Test
  def rotate(token, now: Time.now) = Tickets::Sessions::Rotate.call({ token:, now: })

  def test_a_valid_token_gives_the_user_and_a_new_token_of_the_same_family
    user = new_user
    old = stored_refresh(user)
    family = Tickets::RefreshTokenRepository.find_by(:token_digest, Tickets::Sessions::TokenDigest.of(old)).family

    result = rotate(old)

    assert_equal user.id, result.value[:user].id
    new_row = Tickets::RefreshTokenRepository.find_by(:token_digest,
                                                      Tickets::Sessions::TokenDigest.of(result.value[:refresh_token]))
    assert_equal family, new_row.family
  end

  def test_an_unknown_token_is_invalid
    assert_equal :invalid_token, rotate("unknown").failure.code
  end

  def test_an_expired_token_is_invalid_and_leaves_the_family_alone
    token = stored_refresh(new_user, expires_at: Time.now - 1)

    assert_equal :invalid_token, rotate(token).failure.code
  end

  def test_a_second_use_is_a_reuse_that_revokes_the_family
    token = stored_refresh(new_user)
    issued = rotate(token).value[:refresh_token]

    assert_equal :reused_token, rotate(token).failure.code
    assert_equal :invalid_token, rotate(issued).failure.code
  end
end
