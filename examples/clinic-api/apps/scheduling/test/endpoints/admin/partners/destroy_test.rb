# frozen_string_literal: true

require "test_helper"

class Scheduling::Admin::Partners::DestroyTest < Minitest::Test
  def revoke(id, token: admin_token(new_administrator))
    http(:delete, "/admin/partners/#{id}", key: nil, token:)
  end

  def test_revoking_records_the_time_and_the_key_stops_working
    issued = issue_partner

    response = revoke(issued[:id])

    assert_equal 200, response.status
    assert json(response)["revoked_at"]
    assert_equal 401, http(:get, "/v2/doctors", key: issued[:key]).status
  end

  def test_the_demo_partner_is_422_and_keeps_its_key
    demo = Scheduling::PartnerRepository.create(name: "Demo", key_digest: Scheduling::Partners::Key.digest("demo-k"),
                                                demo: true)

    response = revoke(demo.id)

    assert_equal 422, response.status
    assert_nil Scheduling::PartnerRepository.find(demo.id).revoked_at
  end

  def test_an_unknown_partner_is_404
    assert_equal 404, revoke(999_999).status
  end

  def test_without_an_admin_token_is_401
    issued = issue_partner

    assert_equal 401, revoke(issued[:id], token: nil).status
    assert_equal 200, http(:get, "/v2/doctors", key: issued[:key]).status
  end
end
