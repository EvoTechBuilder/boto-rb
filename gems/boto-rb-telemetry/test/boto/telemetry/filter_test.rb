# frozen_string_literal: true

require "test_helper"

class FilterTest < Minitest::Test
  def setup
    @filter = Boto::Telemetry::Filter.new
  end

  def test_masks_each_default_term
    %w[password passwd secret token authorization api_key apikey cookie session].each do |name|
      assert @filter.filtered?(name), "expected #{name} to be filtered"
    end
  end

  def test_matches_terms_inside_names_case_insensitively
    %w[user_password X-Api-Key api-key AccessToken SESSION_ID Set-Cookie].each do |name|
      assert @filter.filtered?(name), "expected #{name} to be filtered"
    end
  end

  def test_keeps_common_names
    %w[page q id sort limit name].each do |name|
      refute @filter.filtered?(name), "expected #{name} to stay"
    end
  end

  def test_extra_terms_add_to_the_defaults
    filter = Boto::Telemetry::Filter.new(extra: %w[cpf])

    assert filter.filtered?("cpf")
    assert filter.filtered?("holder-CPF")
    assert filter.filtered?("token")
    refute @filter.filtered?("cpf")
  end

  def test_masks_values_of_sensitive_params_and_keeps_the_rest_raw
    query = "page=2&token=abc%20d&q=a+b&api-key=xyz"

    assert_equal "page=2&token=[FILTERED]&q=a+b&api-key=[FILTERED]", @filter.query(query)
  end

  def test_keeps_order_when_a_param_repeats
    query = "id=1&token=a&id=2&token=b"

    assert_equal "id=1&token=[FILTERED]&id=2&token=[FILTERED]", @filter.query(query)
  end

  def test_keeps_params_without_value_as_they_are
    assert_equal "a&b=1&token", @filter.query("a&b=1&token")
  end

  def test_masks_encoded_names
    assert_equal "%74oken=[FILTERED]", @filter.query("%74oken=abc")
  end

  def test_returns_empty_and_nil_queries_as_they_came
    assert_equal "", @filter.query("")
    assert_nil @filter.query(nil)
  end

  def test_masks_presigned_url_signature_and_credential
    query = "X-Amz-Signature=abc&X-Amz-Credential=def&X-Amz-Expires=300"

    assert_equal "X-Amz-Signature=[FILTERED]&X-Amz-Credential=[FILTERED]&X-Amz-Expires=300",
                 @filter.query(query)
  end

  def test_keeps_a_trailing_separator
    assert_equal "a=1&", @filter.query("a=1&")
  end

  def test_masks_code_and_state_by_exact_name
    assert_equal "code=[FILTERED]&state=[FILTERED]", @filter.query("code=abc&state=xyz")
    assert @filter.filtered?("CODE")
    assert @filter.filtered?("State")
  end

  def test_exact_terms_do_not_match_inside_other_names
    %w[zipcode encode estate codec states].each do |name|
      refute @filter.filtered?(name), "expected #{name} to stay"
    end
    assert_equal "zipcode=1&estate=2", @filter.query("zipcode=1&estate=2")
  end

  def test_default_terms_still_match_inside_names
    assert @filter.filtered?("api_token_x")
    assert_equal "api_token_x=[FILTERED]", @filter.query("api_token_x=abc")
  end

  def test_extra_terms_do_not_make_exact_terms_match_inside_names
    filter = Boto::Telemetry::Filter.new(extra: %w[cpf])

    refute filter.filtered?("zipcode")
    assert filter.filtered?("code")
  end
end
