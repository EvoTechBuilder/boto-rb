# frozen_string_literal: true

require "test_helper"

class ClaimsRequestTest < Minitest::Test
  def request(hash) = Boto::Oidc::ClaimsRequest.new(hash)

  def assert_invalid(message, hash)
    error = assert_raises(ArgumentError) { request(hash) }
    assert_equal message, error.message
  end

  def test_rejects_an_unknown_top_level_member
    assert_invalid "claims_request other: unknown member", { other: {} }
  end

  def test_rejects_a_member_that_is_not_a_hash
    assert_invalid "claims_request id_token: must be a Hash", { id_token: nil }
  end

  def test_rejects_a_claim_that_is_not_a_hash_or_nil
    assert_invalid "claims_request id_token.acr: must be a Hash or null", { "id_token" => { "acr" => "x" } }
  end

  def test_rejects_an_essential_that_is_not_boolean
    assert_invalid "claims_request id_token.acr: essential must be true or false",
                   { id_token: { acr: { essential: "yes" } } }
  end

  def test_rejects_an_empty_values
    assert_invalid "claims_request id_token.acr: values must be a non-empty Array",
                   { id_token: { acr: { values: [] } } }
  end

  def test_rejects_values_that_is_not_an_array
    assert_invalid "claims_request id_token.acr: values must be a non-empty Array",
                   { id_token: { acr: { values: "silver" } } }
  end

  def test_rejects_value_and_values_together
    assert_invalid "claims_request id_token.acr: value and values cannot be used together",
                   { id_token: { acr: { value: "a", values: ["b"] } } }
  end

  def test_rejects_an_unknown_key_inside_a_claim
    assert_invalid "claims_request userinfo.email: unknown key mode", { userinfo: { email: { mode: "x" } } }
  end

  def test_rejects_a_key_given_twice
    assert_invalid "claims_request: id_token given twice", { id_token: {}, "id_token" => {} }
  end

  def test_normalizes_symbol_and_string_keys
    symbols = request(id_token: { acr: { essential: true, value: "silver" } })
    strings = request("id_token" => { "acr" => { "essential" => true, "value" => "silver" } })

    expected = { "id_token" => { "acr" => { "essential" => true, "value" => "silver" } } }
    assert_equal expected, symbols.to_h
    assert_equal expected, strings.to_h
  end

  def test_generates_the_json_parameter
    claims = request(id_token: { auth_time: { essential: true } }, userinfo: { email: nil })

    assert_equal '{"id_token":{"auth_time":{"essential":true}},"userinfo":{"email":null}}', claims.to_param
  end

  def test_accepts_an_empty_request
    assert_equal "{}", request({}).to_param
  end

  def test_acr_values_from_value
    claims = request(id_token: { acr: { essential: true, value: "urn:silver" } })

    assert_equal ["urn:silver"], claims.acr_values
    assert_predicate claims, :acr_required?
  end

  def test_acr_values_from_values
    claims = request(id_token: { acr: { essential: true, values: %w[silver gold] } })

    assert_equal %w[silver gold], claims.acr_values
  end

  def test_acr_required_without_values_has_no_acr_values
    claims = request(id_token: { acr: { essential: true } })

    assert_nil claims.acr_values
    assert_predicate claims, :acr_required?
  end

  def test_null_acr_value_counts_as_no_value
    claims = request(id_token: { acr: { essential: true, value: nil } })

    assert_nil claims.acr_values
    assert_predicate claims, :acr_required?
  end

  def test_non_essential_acr_is_not_a_requirement
    claims = request(id_token: { acr: { value: "silver" } })

    assert_nil claims.acr_values
    refute_predicate claims, :acr_required?
  end

  def test_auth_time_required_when_essential
    assert_predicate request(id_token: { auth_time: { essential: true } }), :auth_time_required?
    refute_predicate request(id_token: { auth_time: { essential: false } }), :auth_time_required?
    refute_predicate request(userinfo: { auth_time: { essential: true } }), :auth_time_required?
  end

  def test_non_essential_claims_generate_no_requirement
    claims = request(id_token: { auth_time: nil, acr: { value: "silver" } })

    refute_predicate claims, :auth_time_required?
    refute_predicate claims, :acr_required?
    assert_nil claims.acr_values
  end

  def test_objects_are_frozen
    claims = request(id_token: { acr: { essential: true, values: %w[silver] } }, userinfo: {})

    assert_predicate claims, :frozen?
    assert_predicate claims.to_h, :frozen?
    assert_predicate claims.to_h["id_token"], :frozen?
    assert_predicate claims.to_h["id_token"]["acr"]["values"], :frozen?
    assert_predicate claims.to_h["id_token"]["acr"]["values"].first, :frozen?
    assert_predicate claims.acr_values, :frozen?
    assert_predicate claims.to_param, :frozen?
  end

  def test_does_not_freeze_the_caller_input
    input = { id_token: { acr: { values: ["silver"] } } }

    request(input)

    refute_predicate input[:id_token][:acr][:values], :frozen?
  end
end
