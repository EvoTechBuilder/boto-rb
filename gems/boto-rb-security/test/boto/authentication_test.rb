# frozen_string_literal: true

require "test_helper"

class Boto::AuthenticationTest < Minitest::Test
  AUTHENTICATION = Boto::Authentication

  def test_base_authenticate_must_be_implemented
    assert_raises(NotImplementedError) { AUTHENTICATION.new.call({}) }
  end

  def test_base_rejects_unknown_options
    assert_raises(ArgumentError) { AUTHENTICATION.new(tokens: ["t"]) }
  end

  def test_scheme_inheriting_the_base_uses_header_and_bearer_token_helpers
    scheme = partner_scheme

    assert_equal({ partner: "k1" }, scheme.new.call({ "HTTP_X_PARTNER_KEY" => "k1" }))
    assert_equal({ partner: "t1" }, scheme.new.call({ "HTTP_AUTHORIZATION" => "Bearer t1" }))
    assert_nil scheme.new.call({})
  end

  def test_scheme_inheriting_the_base_answers_401_with_its_challenge
    scheme = partner_scheme
    plugin = Boto::Plugins::Auth.new(env_name: "production", strategy: scheme)

    status, headers, = plugin.call({}, ->(_env) { raise "app must not run when auth fails" })

    assert_equal 401, status
    assert_equal 'Partner realm="Boto"', headers["www-authenticate"]
  end

  def test_secure_compare_uses_the_secrets_helper
    scheme = Class.new(AUTHENTICATION) do
      def authenticate(env) = secure_compare(env["token"], "s3cret") ? { ok: true } : nil
    end

    assert_equal({ ok: true }, scheme.new.call({ "token" => "s3cret" }))
    assert_nil scheme.new.call({ "token" => "wrong" })
  end

  private

  def partner_scheme
    Class.new(AUTHENTICATION) do
      def authenticate(env)
        partner = header(env, "X-Partner-Key") || bearer_token(env)
        { partner: partner } if partner
      end

      def challenge = 'Partner realm="Boto"'
    end
  end
end
