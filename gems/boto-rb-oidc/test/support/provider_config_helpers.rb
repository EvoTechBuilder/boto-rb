# frozen_string_literal: true

# A valid OIDC provider configuration, changed one option at a time by the tests that need it. The environment is a
# positional argument on purpose: a braceless hash of options must reach options, not be read as keywords.
module ProviderConfigHelpers
  ISSUER = "https://sso.example.com"
  REDIRECT_URI = "https://app.example.com/auth/callback"
  TEMPLATE = "https://login.example.com/{tenantid}/v2.0"
  TEMPLATE_DISCOVERY = "https://login.example.com/organizations/v2.0/.well-known/openid-configuration"
  BASE = { issuer: ISSUER, client_id: "pedidos", client_secret: "client-secret-value" }.freeze

  def build_config(options = {}, env_name = "production")
    Boto::Oidc::ProviderConfig.build(provider: :corp, options: BASE.merge(options), default_redirect_uri: REDIRECT_URI,
                                     env_name:)
  end

  def assert_refused(message_part, options = {}, env_name = "production")
    error = assert_raises(ArgumentError) { build_config(options, env_name) }
    assert_includes error.message, message_part
    error
  end
end
