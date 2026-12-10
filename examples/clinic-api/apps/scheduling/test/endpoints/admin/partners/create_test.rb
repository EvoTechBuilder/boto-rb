# frozen_string_literal: true

require "test_helper"

class Scheduling::Admin::Partners::CreateTest < Minitest::Test
  def issue(token, name: "Clinica Leste")
    http(:post, "/admin/partners", body: { name: }, key: nil, token:)
  end

  def test_issuing_returns_the_partner_and_its_key
    token = admin_token(new_administrator)

    response = issue(token)

    assert_equal 200, response.status
    assert_equal "Clinica Leste", json(response)["name"]
    assert_operator json(response)["key"].length, :>=, 40
  end

  def test_the_issued_key_opens_the_partner_routes
    key = json(issue(admin_token(new_administrator)))["key"]

    response = http(:get, "/v2/doctors", key:)

    assert_equal 200, response.status
  end

  def test_without_an_admin_token_is_401
    assert_equal 401, http(:post, "/admin/partners", body: { name: "X" }, key: nil).status
  end

  def test_a_partner_key_is_not_an_admin_token
    response = http(:post, "/admin/partners", body: { name: "X" }, key: partner_key)

    assert_equal 401, response.status
  end

  def test_an_admin_token_is_not_a_partner_key
    response = http(:get, "/v2/doctors", key: nil, token: admin_token(new_administrator))

    assert_equal 401, response.status
  end

  def test_an_expired_admin_token_is_401
    assert_equal 401, issue(expired_admin_token).status
  end

  def test_a_token_signed_with_another_secret_is_401
    assert_equal 401, issue(token_signed_with("another-secret-for-attack-tests-0123456789abcdef")).status
  end
end
