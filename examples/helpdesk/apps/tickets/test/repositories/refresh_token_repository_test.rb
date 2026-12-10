# frozen_string_literal: true

require "test_helper"

class Tickets::RefreshTokenRepositoryTest < Minitest::Test
  def stored(user = new_user)
    Tickets::RefreshTokenRepository.create(user_id: user.id, family: "family-#{SecureRandom.hex(4)}",
                                           token_digest: SecureRandom.hex(32), expires_at: Time.now + 60)
  end

  def test_consume_changes_a_row_once
    row = stored

    assert_equal 1, Tickets::RefreshTokenRepository.consume(row.id, Time.now)
    assert_equal 0, Tickets::RefreshTokenRepository.consume(row.id, Time.now)
  end

  def test_revoke_family_marks_every_token_of_the_family
    row = stored
    other = stored

    assert_equal 1, Tickets::RefreshTokenRepository.revoke_family(row.family, Time.now)
    refute_nil Tickets::RefreshTokenRepository.find(row.id).revoked_at
    assert_nil Tickets::RefreshTokenRepository.find(other.id).revoked_at
  end
end
