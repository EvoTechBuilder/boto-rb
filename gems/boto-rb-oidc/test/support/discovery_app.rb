# frozen_string_literal: true

require "json"

# A Rack app that answers only the discovery path with the metadata a test chose, so load! reads exactly what the
# test announces: no provider, no network.
module DiscoveryApp
  PATH = "/.well-known/openid-configuration"
  ISSUER = ProviderConfigHelpers::ISSUER

  module_function

  def metadata(**announced)
    {
      "issuer" => ISSUER, "authorization_endpoint" => "#{ISSUER}/authorize", "token_endpoint" => "#{ISSUER}/token",
      "jwks_uri" => "#{ISSUER}/jwks"
    }.merge(announced.transform_keys(&:to_s))
  end

  def app(metadata)
    body = JSON.generate(metadata)
    lambda do |env|
      found = env["PATH_INFO"] == PATH
      [found ? 200 : 404, { "content-type" => "application/json" }, [found ? body : "{}"]]
    end
  end
end
