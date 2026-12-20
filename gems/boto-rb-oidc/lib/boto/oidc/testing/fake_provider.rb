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
        REVOCATION_PATH = "/revoke"
        GET = "GET"
        POST = "POST"
        OK = 200
        UNAUTHORIZED = 401
        JSON_TYPE = "application/json"
        USERINFO_JWT_TYPE = "application/jwt"
        AUTHORIZATION_ENV = "HTTP_AUTHORIZATION"
        BEARER_PREFIX = "Bearer "
        ID_TOKEN_ALG = "RS256"
        HMAC_ALG = "HS256"
        ID_TOKEN_LIFETIME = 300
        SUBJECT = "ana"
        KEY_BITS = 2048
        AT_HASH_ALG = "SHA256"
        AT_HASH_BYTES = 16
        WRONG_ACCESS_TOKEN = "outro-access-token"
        JWE_SEGMENT = "ZW5jcnlwdGVk"
        JWE_PARTS = 5
        COMPACT_JWE = Array.new(JWE_PARTS, JWE_SEGMENT).join(".")

        attr_reader :signing_key, :signing_kid, :revoked_tokens

        # clock answers now; key is the RSA key that signs the tokens, generated when left out.
        def initialize(client_id:, client_secret:, redirect_uri:, clock: Time, random: SecureRandom,
                       key: OpenSSL::PKey::RSA.new(KEY_BITS))
          @client_id = client_id
          @client_secret = client_secret
          @clock = clock
          @server = Boto::OAuth2::Testing::FakeServer.new(client_id: client_id, client_secret: client_secret,
                                                          redirect_uri: redirect_uri, random: random)
          @keys = {}
          @nonces = {}
          @kid_count = 0
          @next_id_token = nil
          @publish_kids = true
          @userinfo_claims = nil
          @revoked_tokens = []
          @revocation_status = OK
          publish_key(key)
        end

        # The old keys stay published, so a token signed before the rotation still verifies.
        def rotate_keys!(key: OpenSSL::PKey::RSA.new(KEY_BITS))
          publish_key(key)
          nil
        end

        # The next id_token has these claims (nil removes one), and is signed with alg, key and kid as given.
        def next_id_token(alg: ID_TOKEN_ALG, key: @signing_key, kid: @signing_kid, **claims)
          @next_id_token = default_id_token_spec.merge(claims: claims.transform_keys(&:to_s), alg: alg, key: key,
                                                       kid: kid)
          nil
        end

        # The next id_token is signed with the client_secret (HS256, HS384 or HS512) and has no kid.
        def next_id_token_hmac(alg: HMAC_ALG)
          next_id_token(alg: alg, key: @client_secret, kid: nil)
        end

        # The next id_token has an at_hash of the access token of its reply (correct), or of another token.
        def next_id_token_at_hash(correct: true)
          spec = @next_id_token ||= default_id_token_spec
          spec[:at_hash] = correct
          nil
        end

        # The next id_token is only the five-part compact shape of an encrypted token; nothing in it decodes.
        def next_id_token_encrypted
          @next_id_token = { raw: COMPACT_JWE }
          nil
        end

        # The JWKS publishes the keys without kid from now on.
        def omit_kids!
          @publish_kids = false
          nil
        end

        # The /userinfo answers application/jwt, signed by the signing key, with these claims over iss, aud and sub.
        def userinfo_as_jwt!(**claims)
          @userinfo_claims = claims.transform_keys(&:to_s)
          nil
        end

        # The revocation endpoint answers this status from now on; only the tokens revoked with 200 are kept.
        def answer_revocations_with!(status)
          @revocation_status = status
          nil
        end

        # The query of the last authorization request, as the provider received it.
        def last_authorization_params = @server.last_authorization_params

        # Same as the FakeServer's: the next authorization (or token call) answers the error, with the state, no code.
        def fail_next(endpoint, error)
          @server.fail_next(endpoint, error)
        end

        def call(env)
          request = Rack::Request.new(env)
          case [request.request_method, request.path_info]
          when [GET, DISCOVERY_PATH] then json(OK, discovery)
          when [GET, JWKS_PATH] then json(OK, jwks)
          when [GET, USERINFO_PATH] then userinfo(request)
          when [GET, AUTHORIZE_PATH] then authorize(env, request)
          when [POST, TOKEN_PATH] then token(env, request)
          when [POST, REVOCATION_PATH] then revoke(request)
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

        def default_id_token_spec
          { claims: {}, alg: ID_TOKEN_ALG, key: @signing_key, kid: @signing_kid, at_hash: nil }
        end

        def discovery
          { "issuer" => ISSUER, "authorization_endpoint" => url(AUTHORIZE_PATH), "token_endpoint" => url(TOKEN_PATH),
            "userinfo_endpoint" => url(USERINFO_PATH), "jwks_uri" => url(JWKS_PATH),
            "end_session_endpoint" => url(LOGOUT_PATH), "revocation_endpoint" => url(REVOCATION_PATH),
            "id_token_signing_alg_values_supported" => [ID_TOKEN_ALG] }
        end

        def url(path) = "#{ISSUER}#{path}"

        def jwks
          { "keys" => @keys.map { |kid, key| jwk(kid, key) } }
        end

        def jwk(kid, key)
          exported = JWT::JWK.new(key.public_key, kid: kid).export.transform_keys(&:to_s)
          @publish_kids ? exported : exported.except("kid")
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

          reply = JSON.parse(body.join)
          json(OK, reply.merge("id_token" => id_token(nonce, reply["access_token"])))
        end

        # RFC 7009: the answer is the same for any token, so the token is kept only when the answer is a success.
        def revoke(request)
          @revoked_tokens << request.POST["token"] if @revocation_status == OK
          json(@revocation_status, {})
        end

        def id_token(nonce, access_token)
          spec = @next_id_token || default_id_token_spec
          @next_id_token = nil
          return spec[:raw] if spec[:raw]

          payload = claims_for(nonce).merge(at_hash_claim(spec, access_token), spec[:claims]).compact
          sign(payload, **spec.slice(:alg, :key, :kid))
        end

        def at_hash_claim(spec, access_token)
          return {} if spec[:at_hash].nil?

          { "at_hash" => at_hash(spec[:at_hash] ? access_token : WRONG_ACCESS_TOKEN) }
        end

        # The left half of the digest, in base64url without padding, as RFC 7515 puts it in at_hash.
        def at_hash(access_token)
          half = OpenSSL::Digest.digest(AT_HASH_ALG, access_token)[0, AT_HASH_BYTES]
          [half].pack("m0").tr("+/", "-_").delete("=")
        end

        def sign(payload, alg:, key:, kid:)
          JWT.encode(payload, key, alg, kid ? { "kid" => kid } : {})
        end

        def claims_for(nonce)
          now = @clock.now.to_i
          { "iss" => ISSUER, "aud" => @client_id, "sub" => SUBJECT, "nonce" => nonce, "iat" => now,
            "exp" => now + ID_TOKEN_LIFETIME, "auth_time" => now }
        end

        # Any Bearer token is accepted here: the fake issues no access tokens to check.
        def userinfo(request)
          return json(UNAUTHORIZED, "error" => "invalid_token") unless bearer?(request)
          return userinfo_jwt if @userinfo_claims

          json(OK, "sub" => SUBJECT)
        end

        def userinfo_jwt
          payload = { "iss" => ISSUER, "aud" => @client_id, "sub" => SUBJECT }.merge(@userinfo_claims).compact
          signed = sign(payload, alg: ID_TOKEN_ALG, key: @signing_key, kid: @signing_kid)
          [OK, { "content-type" => USERINFO_JWT_TYPE }, [signed]]
        end

        def bearer?(request)
          request.get_header(AUTHORIZATION_ENV).to_s.start_with?(BEARER_PREFIX)
        end

        def json(status, body) = [status, { "content-type" => JSON_TYPE }, [JSON.generate(body)]]
      end
    end
  end
end
