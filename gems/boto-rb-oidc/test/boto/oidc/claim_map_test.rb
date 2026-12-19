# frozen_string_literal: true

require "test_helper"

class ClaimMapTest < Minitest::Test
  def test_maps_the_default_oidc_claims
    claims = { "sub" => "42", "email" => "ana@loja.com", "email_verified" => true, "name" => "Ana" }

    mapped = Boto::Oidc::ClaimMap.new.map(claims)

    assert_equal({ subject: "42", email: "ana@loja.com", email_verified: true, name: "Ana", roles: nil }, mapped)
  end

  def test_maps_a_field_to_another_claim_name
    map = Boto::Oidc::ClaimMap.new(claims: { email: :preferred_username })

    assert_equal "ana@corp.com", map.map({ "preferred_username" => "ana@corp.com" })[:email]
  end

  def test_maps_a_field_to_a_nested_path
    map = Boto::Oidc::ClaimMap.new(claims: { roles: %i[realm_access roles] })
    claims = { "realm_access" => { "roles" => %w[admin] } }

    assert_equal %w[admin], map.map(claims)[:roles]
  end

  def test_nested_path_is_nil_when_an_object_is_missing_or_not_an_object
    map = Boto::Oidc::ClaimMap.new(claims: { roles: %i[realm_access roles] })

    assert_nil map.map({})[:roles]
    assert_nil map.map({ "realm_access" => "admin" })[:roles]
  end

  def test_accepts_string_keys_in_the_config
    map = Boto::Oidc::ClaimMap.new(claims: { "name" => "display_name" })

    assert_equal "Ana", map.map({ "display_name" => "Ana" })[:name]
  end

  def test_result_and_config_are_frozen
    map = Boto::Oidc::ClaimMap.new(claims: { roles: %i[realm_access roles] }, require_claims: { hd: "loja.com" })

    assert_predicate map, :frozen?
  end

  def test_rejects_an_unknown_field
    error = assert_raises(ArgumentError) { Boto::Oidc::ClaimMap.new(claims: { nome: "x" }) }

    assert_match(/unknown field/, error.message)
  end

  def test_rejects_an_invalid_path
    [[], [:realm_access, 1], 42, [nil]].each do |path|
      assert_raises(ArgumentError, "path #{path.inspect}") do
        Boto::Oidc::ClaimMap.new(claims: { roles: path })
      end
    end
  end

  def test_rejects_claims_that_are_not_a_hash
    assert_raises(ArgumentError) { Boto::Oidc::ClaimMap.new(claims: [:email]) }
  end

  def test_no_requirements_pass
    assert_nil Boto::Oidc::ClaimMap.new.missing_requirement({})
  end

  def test_missing_required_claim_is_reported
    map = Boto::Oidc::ClaimMap.new(require_claims: { hd: "loja.com" })

    assert_equal "hd", map.missing_requirement({ "sub" => "42" })
  end

  def test_required_claim_with_another_value_is_reported
    map = Boto::Oidc::ClaimMap.new(require_claims: { hd: "loja.com" })

    assert_equal "hd", map.missing_requirement({ "hd" => "gmail.com" })
    assert_nil map.missing_requirement({ "hd" => "loja.com" })
  end

  def test_list_of_accepted_values
    map = Boto::Oidc::ClaimMap.new(require_claims: { "role" => %w[admin editor] })

    assert_nil map.missing_requirement({ "role" => "admin" })
    assert_nil map.missing_requirement({ "role" => "editor" })
    assert_equal "role", map.missing_requirement({ "role" => "viewer" })
  end

  def test_first_failing_requirement_in_declared_order_is_reported
    map = Boto::Oidc::ClaimMap.new(require_claims: { hd: "loja.com", acr: "mfa" })

    assert_equal "acr", map.missing_requirement({ "hd" => "loja.com", "acr" => "pwd" })
    assert_equal "hd", map.missing_requirement({ "acr" => "mfa" })
  end

  def test_accepts_symbol_names_in_require_claims
    map = Boto::Oidc::ClaimMap.new(require_claims: { hd: "loja.com" })

    assert_nil map.missing_requirement({ "hd" => "loja.com" })
  end

  def test_rejects_an_empty_or_nil_required_value
    [[], nil].each do |value|
      assert_raises(ArgumentError, "value #{value.inspect}") do
        Boto::Oidc::ClaimMap.new(require_claims: { hd: value })
      end
    end
  end

  def test_rejects_require_claims_that_are_not_a_hash
    assert_raises(ArgumentError) { Boto::Oidc::ClaimMap.new(require_claims: ["hd"]) }
  end
end
