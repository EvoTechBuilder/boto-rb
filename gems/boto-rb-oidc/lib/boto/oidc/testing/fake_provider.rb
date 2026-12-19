# frozen_string_literal: true

require "json"
require "jwt"
require "openssl"
require "rack/request"
require "rack/utils"
require "securerandom"
require "uri"

module Boto
  module Oidc
    module Testing
      # An OpenID provider in Rack, with no network. The OAuth 2.0 endpoints are the FakeServer's; this adds the
      # discovery, the JWKS, the id_token in the token reply and /userinfo. next_id_token makes the next id_token wrong.
      class FakeProvider
        ISSUER = "https://provider.test"
        DISCOVERY_PATH = "/.well-known/openid-configuration"
        JWKS_PATH = "/jwks"
        AUTHORIZE_PATH = "/authorize"
        TOKEN_PATH = "/token"
        USERINFO_PATH = "/userinfo"
        LOGOUT_PATH = "/logout"
        GET = "GET"
        POST = "POST"
        OK = 200
        UNAUTHORIZED = 401
        JSON_TYPE = "application/json"
        AUTHORIZATION_ENV = "HTTP_AUTHORIZATION"
        BEARER_PREFIX = "Bearer "
        ID_TOKEN_ALG = "RS256"
        ID_TOKEN_LIFETIME = 300
        SUBJECT = "ana"
        KEY_BITS = 2048

        attr_reader :signing_key, :signing_kid

        # clock answers now; key is the RSA key that signs the tokens, generated when left out.
        def initialize(client_id:, client_secret:, redirect_uri:, clock: Time, random: SecureRandom,
                       key: OpenSSL::PKey::RSA.new(KEY_BITS))
          @client_id = client_id
          @clock = clock
          @server = Boto::OAuth2::Testing::FakeServer.new(client_id: client_id, client_secret: client_secret,
                                                          redirect_uri: redirect_uri, random: random)
          @keys = {}
          @nonces = {}
          @kid_count = 0
          @next_id_token = nil
          publish_key(key)
        end

        # The old keys stay published, so a token signed before the rotation still verifies.
        def rotate_keys!(key: OpenSSL::PKey::RSA.new(KEY_BITS))
          publish_key(key)
          nil
        end

        # The next id_token has these claims (nil removes one), and is signed with alg, key and kid as given.
        def next_id_token(alg: ID_TOKEN_ALG, key: @signing_key, kid: @signing_kid, **claims)
          @next_id_token = { claims: claims.transform_keys(&:to_s), alg: alg, key: key, kid: kid }
          nil
        end

        def call(env)
          request = Rack::Request.new(env)
          case [request.request_method, request.path_info]
          when [GET, DISCOVERY_PATH] then json(OK, discovery)
          when [GET, JWKS_PATH] then json(OK, jwks)
          when [GET, USERINFO_PATH] then userinfo(request)
          when [GET, AUTHORIZE_PATH] then authorize(env, request)
          when [POST, TOKEN_PATH] then token(env, request)
          else @server.call(env)
          end
        end

        private

        def publish_key(key)
          @kid_count += 1
          @signing_kid = "key-#{@kid_count}"
          @signing_key = key
          @keys[@signing_kid] = key
        end

        def discovery
          { "issuer" => ISSUER, "authorization_endpoint" => url(AUTHORIZE_PATH), "token_endpoint" => url(TOKEN_PATH),
            "userinfo_endpoint" => url(USERINFO_PATH), "jwks_uri" => url(JWKS_PATH),
            "end_session_endpoint" => url(LOGOUT_PATH), "id_token_signing_alg_values_supported" => [ID_TOKEN_ALG] }
        end

        def url(path) = "#{ISSUER}#{path}"

        def jwks
          { "keys" => @keys.map { |kid, key| JWT::JWK.new(key.public_key, kid: kid).export.transform_keys(&:to_s) } }
        end

        # The nonce of the authorization is kept by its code, as the provider does, to put it in the id_token.
        def authorize(env, request)
          status, headers, body = @server.call(env)
          code = authorization_code(headers)
          @nonces[code] = request.GET["nonce"] if code
          [status, headers, body]
        end

        def authorization_code(headers)
          location = headers["location"]
          location && Rack::Utils.parse_query(URI(location).query)["code"]
        end

        def token(env, request)
          nonce = @nonces.delete(request.POST["code"])
          status, headers, body = @server.call(env)
          return [status, headers, body] unless status == OK

          json(OK, JSON.parse(body.join).merge("id_token" => id_token(nonce)))
        end

        def id_token(nonce)
          spec = @next_id_token || { claims: {}, alg: ID_TOKEN_ALG, key: @signing_key, kid: @signing_kid }
          @next_id_token = nil
          payload = claims_for(nonce).merge(spec[:claims]).compact
          JWT.encode(payload, spec[:key], spec[:alg], spec[:kid] ? { "kid" => spec[:kid] } : {})
        end

        def claims_for(nonce)
          now = @clock.now.to_i
          { "iss" => ISSUER, "aud" => @client_id, "sub" => SUBJECT, "nonce" => nonce, "iat" => now,
            "exp" => now + ID_TOKEN_LIFETIME, "auth_time" => now }
        end

        # Any Bearer token is accepted here: the fake issues no access tokens to check.
        def userinfo(request)
          return json(UNAUTHORIZED, "error" => "invalid_token") unless bearer?(request)

          json(OK, "sub" => SUBJECT)
        end

        def bearer?(request)
          request.get_header(AUTHORIZATION_ENV).to_s.start_with?(BEARER_PREFIX)
        end

        def json(status, body) = [status, { "content-type" => JSON_TYPE }, [JSON.generate(body)]]
      end
    end
  end
end
