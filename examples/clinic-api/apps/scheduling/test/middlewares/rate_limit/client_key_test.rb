# frozen_string_literal: true

require "test_helper"

class Scheduling::Middlewares::RateLimit::ClientKeyTest < Minitest::Test
  FIXED_IP = ->(_env) { "203.0.113.7" }

  def key_for(env) = Scheduling::Middlewares::RateLimit::ClientKey.new(client_ip: FIXED_IP).call(env)

  def test_a_partner_gets_its_own_bucket
    first = { Boto::Endpoint::PRINCIPAL_KEY => { key_digest: "a1" } }
    second = { Boto::Endpoint::PRINCIPAL_KEY => { key_digest: "b2" } }

    refute_equal key_for(first), key_for(second)
    assert_equal key_for(first), key_for(first)
  end

  def test_a_request_without_a_partner_falls_back_to_the_client_ip
    assert_equal "ip:203.0.113.7", key_for({})
  end

  def test_an_admin_principal_without_a_partner_falls_back_to_the_client_ip
    env = { Boto::Endpoint::PRINCIPAL_KEY => { sub: 9, role: "admin" } }

    assert_equal "ip:203.0.113.7", key_for(env)
  end

  def test_a_partner_and_an_anonymous_client_never_share_a_bucket
    partner = { Boto::Endpoint::PRINCIPAL_KEY => { key_digest: "a1" } }

    refute_equal key_for(partner), key_for({})
  end
end
