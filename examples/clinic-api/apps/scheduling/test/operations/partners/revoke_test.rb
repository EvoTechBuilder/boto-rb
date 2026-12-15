# frozen_string_literal: true

require "test_helper"

class Scheduling::Partners::RevokeTest < Minitest::Test
  def revoke(id, now: Time.utc(2030, 1, 1)) = Scheduling::Partners::Revoke.call({ id:, now: })

  def test_revoking_records_the_time
    partner = issue_partner
    now = Time.utc(2030, 1, 1, 12)

    result = revoke(partner[:id], now:)

    assert_predicate result, :success?
    assert_equal now, Scheduling::PartnerRepository.find(partner[:id]).revoked_at
  end

  def test_an_unknown_partner_fails_with_not_found
    result = revoke(999_999)

    assert_equal :partner_not_found, result.failure.code
  end

  def test_the_demo_partner_cannot_be_revoked
    demo = Scheduling::PartnerRepository.create(name: "Demo", key_digest: Scheduling::Partners::Key.digest("demo-k"),
                                                demo: true)

    result = revoke(demo.id)

    assert_equal :demo_partner, result.failure.code
    assert_nil Scheduling::PartnerRepository.find(demo.id).revoked_at
  end
end
