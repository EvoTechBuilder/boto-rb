# frozen_string_literal: true

require "jwt"
require "json"
require "openssl"
require "securerandom"
require "uri"

module Boto
  module OAuth2
    # Calls the token endpoint: the authorization_code exchange and client_credentials, with the client authentication
    # the provider takes. The network goes only through the injected HTTP client.
    class TokenRequest
      Tokens = Data.define(:access_token, :token_type, :refresh_token, :id_token, :scope, :expires_at) do
        def inspect = "#<#{self.class} expires_at=#{expires_at.inspect}>"

        alias_method :to_s, :inspect
      end

      TOKEN_AUTHS = %i[client_secret_basic client_secret_post client_secret_jwt private_key_jwt none].freeze
      TOKEN_RESPONSES = %i[json form].freeze
      DEFAULT_TOKEN_AUTH = :client_secret_basic
      DEFAULT_TOKEN_HEADERS = { "Accept" => "application/json" }.freeze
      RESERVED_HEADERS = %w[authorization content-type].freeze
      # Set by the gem itself, so token_params cannot override them.
      PROTOCOL_PARAMS = %w[grant_type code redirect_uri code_verifier scope client_id client_secret client_assertion
                           client_assertion_type refresh_token].freeze
      JWT_BEARER_TYPE = "urn:ietf:params:oauth:client-assertion-type:jwt-bearer"
      # Short on purpose: the assertion is used once, right after it is built.
      ASSERTION_TTL = 60
      ASSERTION_ID_BYTES = 16
      JWT_ALGORITHMS = { OpenSSL::PKey::RSA => "RS256", OpenSSL::PKey::EC => "ES256" }.freeze
      # HMAC key length of the hash (RFC 7518, 3.2): a shorter client_secret is refused.
      SECRET_ALGORITHM = "HS256"
      MIN_SECRET_BYTES = 32
      SUCCESS_STATUSES = (200..299)
      ERROR_KEY = "error"
      # Provider error codes are lowercase words; anything else is left out of the message.
      ERROR_CODE = /\A[a-z_]{1,64}\z/
      ACCESS_TOKEN_KEY = "access_token"
      EXPIRES_IN_KEY = "expires_in"
      AUTHORIZATION = "authorization"
      BASIC_PREFIX = "Basic "
      TOKEN_BODY_MESSAGE = "provider sent a token response without an access_token"
      TOKEN_TYPE_KEY = "token_type"
      BEARER = "bearer"
      TOKEN_TYPE_MESSAGE = "provider sent a token response without a bearer token_type"

      def initialize(client_id:, token_url:, http:, client_secret: nil, private_key: nil, private_key_id: nil,
                     token_auth: DEFAULT_TOKEN_AUTH, token_params: {}, token_headers: DEFAULT_TOKEN_HEADERS,
                     token_response: :json, clock: Time)
        @client_id = client_id.to_s
        @client_secret = client_secret&.to_s
        @private_key = private_key
        @private_key_id = private_key_id&.to_s
        @token_url = token_url.to_s
        @http = http
        @token_auth = token_auth
        @token_params = token_params.to_h { |name, value| [name.to_s, value] }.freeze
        @token_headers = token_headers
        @token_response = token_response
        @clock = clock
        check_options!
      end

      def authorization_code(code:, redirect_uri:, code_verifier: nil)
        protocol = { "grant_type" => "authorization_code", "code" => code, "redirect_uri" => redirect_uri }
        protocol["code_verifier"] = code_verifier if code_verifier
        exchange(protocol)
      end

      def client_credentials(scopes: [])
        protocol = { "grant_type" => "client_credentials" }
        protocol["scope"] = scopes.join(" ") if scopes.any?
        exchange(protocol)
      end

      # The provider may answer without a new refresh_token; the caller keeps the one it had then.
      def refresh(refresh_token:)
        exchange("grant_type" => "refresh_token", "refresh_token" => refresh_token)
      end

      private

      def check_options!
        check_one_of!("token_auth", @token_auth, TOKEN_AUTHS)
        check_one_of!("token_response", @token_response, TOKEN_RESPONSES)
        check_credentials!
        check_token_params!
        check_token_headers!
      end

      def check_one_of!(name, value, allowed)
        return if allowed.include?(value)

        raise ArgumentError, "#{name} must be one of #{allowed.join(', ')}"
      end

      def check_credentials!
        case @token_auth
        when :client_secret_basic, :client_secret_post
          raise ArgumentError, "#{@token_auth} needs client_secret" if @client_secret.nil?
        when :client_secret_jwt
          check_jwt_secret!
        when :private_key_jwt
          check_private_key!
        end
      end

      def check_jwt_secret!
        raise ArgumentError, "client_secret_jwt needs client_secret" if @client_secret.nil?
        return if @client_secret.bytesize >= MIN_SECRET_BYTES

        raise ArgumentError, "client_secret_jwt needs a client_secret of at least #{MIN_SECRET_BYTES} bytes"
      end

      def check_private_key!
        return if JWT_ALGORITHMS.key?(@private_key.class)

        raise ArgumentError, "private_key_jwt needs an RSA or EC private_key"
      end

      def check_token_params!
        overlap = @token_params.keys & PROTOCOL_PARAMS
        raise ArgumentError, "token_params cannot set #{overlap.join(', ')}" unless overlap.empty?
      end

      def check_token_headers!
        reserved = @token_headers.keys.map { |name| name.to_s.downcase } & RESERVED_HEADERS
        raise ArgumentError, "token_headers cannot set #{reserved.join(', ')}" unless reserved.empty?
      end

      def exchange(protocol)
        response = @http.post(@token_url, form: form_for(protocol), headers: request_headers)
        payload = payload_of(response)
        check_status!(response.status, payload)
        build_tokens(payload)
      end

      def form_for(protocol)
        protocol.merge(client_form).merge(@token_params)
      end

      def client_form
        case @token_auth
        when :client_secret_post then { "client_id" => @client_id, "client_secret" => @client_secret }
        when :none then { "client_id" => @client_id }
        when :private_key_jwt, :client_secret_jwt
          { "client_id" => @client_id, "client_assertion_type" => JWT_BEARER_TYPE,
            "client_assertion" => client_assertion }
        else {}
        end
      end

      def request_headers
        return @token_headers unless @token_auth == :client_secret_basic

        @token_headers.merge(AUTHORIZATION => basic_authorization)
      end

      # Form-encodes id and secret before base64 (RFC 6749, 2.3.1). pack("m0") is base64 without the base64 gem.
      def basic_authorization
        credentials = "#{URI.encode_www_form_component(@client_id)}:#{URI.encode_www_form_component(@client_secret)}"
        "#{BASIC_PREFIX}#{[credentials].pack('m0')}"
      end

      def client_assertion
        now = @clock.now.to_i
        claims = { iss: @client_id, sub: @client_id, aud: @token_url,
                   jti: SecureRandom.urlsafe_base64(ASSERTION_ID_BYTES), iat: now, exp: now + ASSERTION_TTL }
        JWT.encode(claims, assertion_key, assertion_algorithm, assertion_headers)
      end

      def assertion_key = @token_auth == :client_secret_jwt ? @client_secret : @private_key

      def assertion_algorithm
        return SECRET_ALGORITHM if @token_auth == :client_secret_jwt

        JWT_ALGORITHMS.fetch(@private_key.class)
      end

      def assertion_headers
        @private_key_id ? { kid: @private_key_id } : {}
      end

      # Never raises: a body that does not decode is reported by the status, not by its content.
      def payload_of(response)
        body = response.body.is_a?(Hash) ? response.body : decode_text(response.body)
        body if body.is_a?(Hash)
      rescue JSON::ParserError, ArgumentError
        nil
      end

      def decode_text(text)
        return unless text.is_a?(String)
        return JSON.parse(text) if @token_response == :json

        URI.decode_www_form(text).to_h
      end

      # A provider error is reported by its code only: the body can echo the code or the secret.
      def check_status!(status, payload)
        return unless payload&.key?(ERROR_KEY) || !SUCCESS_STATUSES.cover?(status)

        raise TokenError, refusal_message(status, payload)
      end

      def refusal_message(status, payload)
        code = payload&.dig(ERROR_KEY)
        return "provider refused the token request: #{code}" if code.is_a?(String) && ERROR_CODE.match?(code)

        "provider refused the token request (status #{status})"
      end

      def build_tokens(payload)
        raise InvalidBody, TOKEN_BODY_MESSAGE unless valid_token_payload?(payload)
        raise InvalidBody, TOKEN_TYPE_MESSAGE unless bearer?(payload[TOKEN_TYPE_KEY])

        Tokens.new(access_token: payload[ACCESS_TOKEN_KEY], token_type: payload[TOKEN_TYPE_KEY],
                   refresh_token: payload["refresh_token"], id_token: payload["id_token"], scope: payload["scope"],
                   expires_at: expires_at(payload[EXPIRES_IN_KEY]))
      end

      def valid_token_payload?(payload)
        payload.is_a?(Hash) && payload[ACCESS_TOKEN_KEY].is_a?(String)
      end

      # RFC 6750 and OpenID Connect Core 3.1.3.3: the scheme name is compared without case.
      def bearer?(token_type)
        token_type.is_a?(String) && token_type.casecmp?(BEARER)
      end

      # A form body carries expires_in as a string, so it goes through Integer.
      def expires_at(expires_in)
        seconds = Integer(expires_in, exception: false)
        @clock.now + seconds if seconds
      end
    end
  end
end
