# frozen_string_literal: true

require "test_helper"

class SchedulingPartnerAuthTest < Minitest::Test
  def test_an_active_key_opens_the_partner_routes
    assert_equal 200, http(:get, "/v2/doctors").status
  end

  def test_a_revoked_key_is_401
    issued = issue_partner
    Scheduling::Partners::Revoke.call({ id: issued[:id], now: Time.now })

    assert_equal 401, http(:get, "/v2/doctors", key: issued[:key]).status
  end

  def test_a_missing_key_is_401
    assert_equal 401, http(:get, "/v2/doctors", key: nil).status
  end

  def test_an_unknown_key_is_401
    assert_equal 401, http(:get, "/v2/doctors", key: "never-issued-key").status
  end

  def test_an_admin_token_alone_is_401_on_the_partner_routes
    response = http(:get, "/v2/doctors", key: nil, token: admin_token(new_administrator))

    assert_equal 401, response.status
  end
end
