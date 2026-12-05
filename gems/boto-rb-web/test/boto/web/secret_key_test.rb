# frozen_string_literal: true

require "test_helper"

# The key logic is tested in boto-rb-security; here only the web name must point to it.
class WebSecretKeyTest < Minitest::Test
  def test_web_name_is_the_security_module
    assert_same Boto::Security::SecretKey, Boto::Web::SecretKey
  end

  def test_web_name_reaches_the_missing_error_and_the_subkey
    assert_raises(Boto::Web::SecretKey::Missing) do
      Boto::Web::SecretKey.secret(env: {}, environment: "production")
    end
    assert_equal 32, Boto::Web::SecretKey.subkey(:snapshot, secret: "x" * 32).bytesize
  end
end
