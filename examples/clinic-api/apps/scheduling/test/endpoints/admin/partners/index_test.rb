# frozen_string_literal: true

require "test_helper"

class Scheduling::Admin::Partners::IndexTest < Minitest::Test
  def test_lists_the_partners_without_any_key
    token = admin_token(new_administrator)
    issued = issue_partner(name: "Clinica Oeste")

    response = http(:get, "/admin/partners", key: nil, token:)

    assert_equal 200, response.status
    listed = json(response).find { _1["id"] == issued[:id] }
    assert_equal "Clinica Oeste", listed["name"]
    assert_equal %w[demo id name revoked_at], listed.keys.sort
    refute_includes response.body, issued[:key]
  end

  def test_without_an_admin_token_is_401
    assert_equal 401, http(:get, "/admin/partners", key: nil).status
  end
end
