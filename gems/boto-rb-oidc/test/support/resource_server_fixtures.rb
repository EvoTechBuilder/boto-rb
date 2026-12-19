# frozen_string_literal: true

require "jwt"
require "rack/mock"
require_relative "jwks_fixtures"

# A provider for the resource server tests: HTTP replies by URL, counted, with no network. The keys and the
# replies of JwksFixtures are reused; the tokens carry the claims of an access token of AUDIENCE.
module ResourceServerFixtures
  ISSUER = "https://sso.example.com/realms/corp"
  DISCOVERY_URL = "#{ISSUER}/.well-known/openid-configuration".freeze
  JWKS_URL = "#{ISSUER}/protocol/openid-connect/certs".freeze
  AUDIENCE = "orders-api"
  KID = "rsa-1"
  ONE_MINUTE = 60
  HTTP_OK = 200

  # Replies by URL. publish swaps the reply of one URL, as a provider does when it rotates its keys.
  class RoutedHttp
    attr_reader :calls

    def initialize(replies)
      @replies = replies
      @calls = []
    end

    def get(url, **)
      @calls << url
      @replies.fetch(url)
    end

    def allows_scheme?(uri) = uri.scheme == "https"

    def publish(url, reply)
      @replies[url] = reply
      nil
    end
  end

  module_function

  def routed_http(jwks: [JwksFixtures::RSA_KEY])
    RoutedHttp.new(
      DISCOVERY_URL => discovery_reply,
      JWKS_URL => jwks_reply(*jwks.map.with_index(1) { |key, index| jwk_for(key, index) })
    )
  end

  def discovery_reply
    body = { "issuer" => ISSUER, "authorization_endpoint" => "#{ISSUER}/auth", "token_endpoint" => "#{ISSUER}/token",
             "jwks_uri" => JWKS_URL }
    JwksFixtures::Reply.new(status: HTTP_OK, headers: {}, body: body)
  end

  def jwks_reply(*keys) = JwksFixtures.jwks_reply(*keys)

  # The kid of the n-th key of the list: the first is KID, the others rsa-2, rsa-3...
  def jwk_for(key, index)
    kid = index == 1 ? KID : "rsa-#{index}"
    JwksFixtures.jwk(key, kid)
  end

  def access_claims(now: Time.now.to_i, **claims)
    { "iss" => ISSUER, "aud" => AUDIENCE, "sub" => "ana", "exp" => now + ONE_MINUTE, "iat" => now,
      "scope" => "orders:read" }.merge(claims.transform_keys(&:to_s))
  end

  def sign(claims, key: JwksFixtures::RSA_KEY, kid: KID, alg: "RS256")
    JWT.encode(claims, key, alg, { "kid" => kid })
  end

  def bearer_env(token)
    Rack::MockRequest.env_for("/", "HTTP_AUTHORIZATION" => "Bearer #{token}")
  end
end
