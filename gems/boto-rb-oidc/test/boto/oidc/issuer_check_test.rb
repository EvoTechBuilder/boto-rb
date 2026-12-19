# frozen_string_literal: true

require "test_helper"

class IssuerCheckTest < Minitest::Test
  TEMPLATE = "https://login.microsoftonline.com/{tenantid}/v2.0"
  TENANT_A = "0c9e0000-aaaa"
  TENANT_B = "7f1d0000-bbbb"

  def issuer_for(tenant)
    TEMPLATE.sub("{tenantid}", tenant)
  end

  def template_check(**)
    Boto::Oidc::IssuerCheck.new(issuer_template: TEMPLATE, **)
  end

  def test_fixed_issuer_matches_only_the_exact_iss
    check = Boto::Oidc::IssuerCheck.new(issuer: "https://sso.loja.com/realms/corp")

    assert check.match?("https://sso.loja.com/realms/corp", {})
    refute check.match?("https://sso.loja.com/realms/other", {})
    refute check.match?(nil, {})
  end

  def test_template_matches_the_iss_of_the_token_tenant
    check = template_check

    assert check.match?(issuer_for(TENANT_A), { "tid" => TENANT_A })
  end

  def test_template_refuses_an_iss_of_another_tenant_even_with_the_right_tid
    check = template_check

    refute check.match?(issuer_for(TENANT_B), { "tid" => TENANT_A })
  end

  def test_template_refuses_a_missing_or_malformed_tid
    check = template_check

    refute check.match?(issuer_for(TENANT_A), {})
    refute check.match?(issuer_for(TENANT_A), { "tid" => "a/b" })
    refute check.match?(issuer_for(TENANT_A), { "tid" => 42 })
  end

  def test_tenant_outside_the_list_is_refused
    check = template_check(tenants: [TENANT_A])

    assert check.match?(issuer_for(TENANT_A), { "tid" => TENANT_A })
    refute check.match?(issuer_for(TENANT_B), { "tid" => TENANT_B })
  end

  def test_omitted_tenants_and_any_accept_any_tenant
    claims = { "tid" => TENANT_B }

    assert template_check.match?(issuer_for(TENANT_B), claims)
    assert template_check(tenants: :any).match?(issuer_for(TENANT_B), claims)
  end

  def test_template_refuses_an_iss_that_does_not_fill_the_template
    check = template_check

    refute check.match?("https://login.microsoftonline.com/#{TENANT_A}/v1.0", { "tid" => TENANT_A })
    refute check.match?("https://evil.example/#{TENANT_A}/v2.0", { "tid" => TENANT_A })
  end

  def test_template_checks_the_whole_string_around_the_tenant
    check = Boto::Oidc::IssuerCheck.new(issuer_template: "https://x/{tenantid}/y")

    assert check.match?("https://x/#{TENANT_A}/y", { "tid" => TENANT_A })
    refute check.match?("https://x/#{TENANT_A}/yy", { "tid" => TENANT_A })
  end

  def test_check_is_frozen
    assert_predicate template_check(tenants: [TENANT_A]), :frozen?
  end

  def test_rejects_both_issuer_and_issuer_template
    error = assert_raises(ArgumentError) do
      Boto::Oidc::IssuerCheck.new(issuer: "https://a", issuer_template: TEMPLATE)
    end

    assert_match(/not both/, error.message)
  end

  def test_rejects_neither_issuer_nor_issuer_template
    error = assert_raises(ArgumentError) { Boto::Oidc::IssuerCheck.new }

    assert_match(/required/, error.message)
  end

  def test_rejects_a_template_without_the_tenant_placeholder
    error = assert_raises(ArgumentError) do
      Boto::Oidc::IssuerCheck.new(issuer_template: "https://login.example.com/v2.0")
    end

    assert_match(/exactly once/, error.message)
  end

  def test_rejects_a_template_with_the_placeholder_twice
    assert_raises(ArgumentError) do
      Boto::Oidc::IssuerCheck.new(issuer_template: "https://x/{tenantid}/{tenantid}")
    end
  end

  def test_rejects_an_invalid_tenants_option
    [[], "any", [""], [42], [TENANT_A, "a/b"]].each do |tenants|
      assert_raises(ArgumentError, "tenants #{tenants.inspect}") do
        template_check(tenants: tenants)
      end
    end
  end

  def test_rejects_tenants_with_a_fixed_issuer
    assert_raises(ArgumentError) do
      Boto::Oidc::IssuerCheck.new(issuer: "https://sso.loja.com", tenants: [TENANT_A])
    end
  end
end
