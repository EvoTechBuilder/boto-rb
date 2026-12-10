# frozen_string_literal: true

require "test_helper"

class SchedulingRateLimitTest < Minitest::Test
  # The limit of config/plugins.rb: the requests a partner may make in one window.
  PARTNER_LIMIT = 300

  def test_a_partner_over_its_limit_is_429_and_another_partner_keeps_its_own
    busy = partner_key
    other = issue_partner[:key]

    PARTNER_LIMIT.times { assert_equal 200, http(:get, "/v2/doctors", key: busy).status }

    assert_equal 429, http(:get, "/v2/doctors", key: busy).status
    assert_equal 200, http(:get, "/v2/doctors", key: other).status
  end
end
