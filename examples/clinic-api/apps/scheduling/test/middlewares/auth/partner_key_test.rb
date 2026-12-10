# frozen_string_literal: true

require "test_helper"

class Scheduling::Middlewares::Auth::PartnerKeyTest < Minitest::Test
  def strategy = Scheduling::Middlewares::Auth::PartnerKey.new

  def test_an_active_key_yields_the_partner_as_principal
    partner = issue_partner(name: "Clinica Norte")

    principal = strategy.call({ "HTTP_X_API_KEY" => partner[:key] })

    assert_equal partner[:id], principal[:partner_id]
    assert_equal "Clinica Norte", principal[:name]
    refute principal[:demo]
  end

  def test_a_revoked_key_yields_no_principal
    partner = issue_partner
    Scheduling::Partners::Revoke.call({ id: partner[:id], now: Time.now })

    assert_nil strategy.call({ "HTTP_X_API_KEY" => partner[:key] })
  end

  def test_an_unknown_key_yields_no_principal
    assert_nil strategy.call({ "HTTP_X_API_KEY" => "never-issued-key" })
  end

  def test_no_header_yields_no_principal
    assert_nil strategy.call({})
  end
end
