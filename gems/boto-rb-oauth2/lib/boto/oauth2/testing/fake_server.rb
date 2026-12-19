# frozen_string_literal: true

require "json"
require "openssl"
require "rack/request"
require "rack/utils"
require "securerandom"
require "uri"

module Boto
  module OAuth2
    module Testing
      # A provider in Rack, with no network. The authorization endpoint approves at once, or refuses once when
      # fail_next(:authorize, ...) is set; the token endpoint checks the client, the code (single use, redirect_uri)
      # and the PKCE verifier, or answers an error once when fail_next(:token, ...) is set. serve_api answers GET
      # for a path, but only with a Bearer token the token endpoint issued.
      class FakeServer
        AUTHORIZE_URL = "https://provider.test/authorize"
        TOKEN_URL = "https://provider.test/token"
        GET = "GET"
        POST = "POST"
        AUTHORIZE_PATH = "/authorize"
        TOKEN_PATH = "/token"
        FOUND = 302
        BAD_REQUEST = 400
        UNAUTHORIZED = 401
        NOT_FOUND = 404
        OK = 200
        CODE_BYTES = 32
        ACCESS_TOKEN_BYTES = 32
        EXPIRES_IN = 3600
        REFRESH_GRANT = "refresh_token"
        JSON_TYPE = "application/json"
        BASIC_PREFIX = "Basic "
        BEARER_PREFIX = "Bearer "
        AUTHORIZATION_ENV = "HTTP_AUTHORIZATION"
        DEFAULT_TOKEN_TYPE = "Bearer"

        # The query of the last authorization request, as received (before any check), for the tests to read.
        attr_reader :last_authorization_params

        def initialize(client_id:, client_secret:, redirect_uri:, random: SecureRandom)
          @client_id = client_id
          @client_secret = client_secret
          @redirect_uri = redirect_uri
          @random = random
          @codes = {}
          @failures = {}
          @api = {}
          @access_tokens = {}
          @refresh_tokens = {}
          @token_type = DEFAULT_TOKEN_TYPE
          @last_authorization_params = {}
        end

        def call(env)
          request = Rack::Request.new(env)
          case [request.request_method, request.path_info]
          when [GET, AUTHORIZE_PATH] then authorize(request.GET)
          when [POST, TOKEN_PATH] then token(request)
          else api(request)
          end
        end

        def fail_next(endpoint, error)
          @failures[endpoint] = error.to_s
        end

        def serve_api(path, body)
          @api[path] = body
        end

        # The token_type of every token reply from now on; nil leaves the member out of the reply.
        def answer_token_type(value)
          @token_type = value
          nil
        end

        # A token the API accepts, as the token endpoint would issue it.
        def issue_access_token
          @random.urlsafe_base64(ACCESS_TOKEN_BYTES).tap { |token| @access_tokens[token] = true }
        end

        def transport = RackTransport.new(self)

        private

        def api(request)
          path = request.path_info
          return json(NOT_FOUND, "error" => "not_found") unless request.request_method == GET && @api.key?(path)
          return json(UNAUTHORIZED, "error" => "invalid_token") unless @access_tokens.key?(bearer(request))

          json(OK, @api.fetch(path))
        end

        def bearer(request)
          header = request.get_header(AUTHORIZATION_ENV).to_s
          header.delete_prefix(BEARER_PREFIX) if header.start_with?(BEARER_PREFIX)
        end

        def authorize(query)
          @last_authorization_params = query
          return json(BAD_REQUEST, "error" => "invalid_request") unless authorize_request_valid?(query)

          failure = take(:authorize)
          return redirect(query["redirect_uri"], "error" => failure, "state" => query["state"]) if failure

          redirect(query["redirect_uri"], "code" => issue_code(query), "state" => query["state"])
        end

        def issue_code(query)
          code = @random.urlsafe_base64(CODE_BYTES)
          @codes[code] = { redirect_uri: query["redirect_uri"], challenge: query["code_challenge"],
                           method: query["code_challenge_method"] || "plain" }
          code
        end

        def authorize_request_valid?(query)
          query["client_id"] == @client_id && query["response_type"] == "code" && query["redirect_uri"] == @redirect_uri
        end

        def token(request)
          form = request.POST
          failure = take(:token)
          return json(BAD_REQUEST, "error" => failure) if failure
          return json(BAD_REQUEST, "error" => "invalid_client") unless client_authenticated?(request, form)
          return refreshed(form) if form["grant_type"] == REFRESH_GRANT

          grant = @codes.delete(form["code"])
          return json(BAD_REQUEST, "error" => "invalid_grant") unless grant_valid?(grant, form)

          json(OK, token_body)
        end

        def client_authenticated?(request, form)
          id, secret = presented_credentials(request, form)
          id == @client_id && Rack::Utils.secure_compare(secret.to_s, @client_secret)
        end

        def presented_credentials(request, form)
          header = request.get_header(AUTHORIZATION_ENV)
          return [form["client_id"], form["client_secret"]] unless header&.start_with?(BASIC_PREFIX)

          id, secret = header.delete_prefix(BASIC_PREFIX).unpack1("m0").split(":", 2)
          [URI.decode_www_form_component(id.to_s), URI.decode_www_form_component(secret.to_s)]
        end

        def grant_valid?(grant, form)
          return false unless grant && grant[:redirect_uri] == form["redirect_uri"]
          return true unless grant[:challenge]

          Rack::Utils.secure_compare(challenge_for(grant[:method], form["code_verifier"].to_s), grant[:challenge])
        end

        # Written again here, not shared with Pkce, so the fake checks the gem against RFC 7636 and not against itself.
        def challenge_for(method, verifier)
          return verifier if method == "plain"

          [OpenSSL::Digest.digest("SHA256", verifier)].pack("m0").tr("+/", "-_").delete("=")
        end

        def refreshed(form)
          return json(BAD_REQUEST, "error" => "invalid_grant") unless @refresh_tokens.key?(form["refresh_token"])

          json(OK, token_body)
        end

        def token_body
          { "access_token" => issue_access_token, "token_type" => @token_type, "expires_in" => EXPIRES_IN,
            "refresh_token" => issue_refresh_token }.compact
        end

        def issue_refresh_token
          @random.urlsafe_base64(ACCESS_TOKEN_BYTES).tap { |token| @refresh_tokens[token] = true }
        end

        def take(endpoint) = @failures.delete(endpoint)

        def redirect(to, params)
          uri = URI(to)
          uri.query = [uri.query, URI.encode_www_form(params.compact)].compact.join("&")
          [FOUND, { "location" => uri.to_s }, []]
        end

        def json(status, body) = [status, { "content-type" => JSON_TYPE }, [JSON.generate(body)]]
      end
    end
  end
end
