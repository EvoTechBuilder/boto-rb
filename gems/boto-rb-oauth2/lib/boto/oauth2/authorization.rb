# frozen_string_literal: true

require "rack/utils"
require "securerandom"
require "uri"

module Boto
  module OAuth2
    # The authorization code flow of one provider. start builds the URL the browser goes to and keeps the pending
    # login (state, PKCE verifier, return path) in the session Hash under session_key; complete checks the callback
    # against it, once, and exchanges the code.
    class Authorization
      Completion = Data.define(:tokens, :return_to, :extra_state, :requirements)

      RESPONSE_TYPE = "code"
      PROMPT = "prompt"
      PROMPT_CONSENT = "consent"
      # OIDC Core 11: offline access is asked with prompt=consent.
      OFFLINE_ACCESS = "offline_access"
      DEFAULT_SCOPE_SEPARATOR = " "
      DEFAULT_SESSION_KEY = "boto.oauth2"
      DEFAULT_STATE_TTL = 300
      DEFAULT_RETURN_TO = "/"
      STATE_BYTES = 32
      # One leading "/", then not "/" or "\" (browsers read "//host" and "/\host" as another site), and no control
      # characters (browsers drop tabs and newlines from URLs, which would turn "/\t/host" into "//host").
      SAFE_PATH = %r{\A/(?![/\\])[^\x00-\x1f\x7f]*\z}
      GENERATED_PARAMS = %w[response_type client_id redirect_uri scope state code_challenge code_challenge_method
                            response_mode].freeze
      # Refused in params: too, because nonce and the secrets belong to each login, not to the configuration.
      PROTOCOL_PARAMS = (GENERATED_PARAMS + %w[nonce code_verifier client_secret request request_uri]).freeze
      ERROR_CODE = /\A[a-z_]{1,64}\z/
      UNKNOWN_ERROR = "unknown"

      def initialize(provider:, authorize_url:, client_id:, redirect_uri:, token_request:, scopes: [],
                     scope_separator: DEFAULT_SCOPE_SEPARATOR, pkce: :s256, params: {}, response_mode: nil,
                     session_key: DEFAULT_SESSION_KEY, state_ttl: DEFAULT_STATE_TTL,
                     return_to_default: DEFAULT_RETURN_TO, random: SecureRandom, clock: Time)
        @provider = provider.to_s
        @authorize_url = ExternalUrl.build(authorize_url).to_s
        @client_id = client_id.to_s
        @redirect_uri = ExternalUrl.build(redirect_uri).to_s
        @token_request = token_request
        @scopes = scopes.map(&:to_s).freeze
        @scope_separator = scope_separator.to_s
        @pkce = Pkce.new(pkce, random: random)
        @params = configured_params(params)
        @response_mode = response_mode&.to_s
        @session_key = session_key.to_s
        @state_ttl = state_ttl
        @return_to_default = checked_return_to(return_to_default)
        @random = random
        @clock = clock
        freeze
      end

      def start(session, return_to: nil, extra_params: {}, extra_state: {}, request: nil)
        check_extra_params!(extra_params)
        request ||= AuthorizationRequest.new
        pkce = @pkce.generate
        state = @random.urlsafe_base64(STATE_BYTES)
        remember(session, state: state, pkce: pkce, return_to: return_to, extra_state: extra_state,
                          requirements: request.requirements)
        ExternalUrl.build(authorize_url(request_params(state, pkce, extra_params, request)))
      end

      # Ends the pending login without the callback, for a check the caller runs before the exchange.
      def discard(session) = session.delete(@session_key)

      def complete(session, params)
        pending = session.delete(@session_key)
        check_pending!(pending, params["state"])
        check_provider_error!(params, pending)
        tokens = exchange(callback_code(params), pending["code_verifier"])
        Completion.new(tokens: tokens, return_to: pending["return_to"], extra_state: pending["extra_state"],
                       requirements: pending.fetch("requirements", {}))
      end

      private

      # The provider refusing the code (reused, expired, wrong verifier) is a failed login for the browser.
      def exchange(code, code_verifier)
        @token_request.authorization_code(code:, redirect_uri: @redirect_uri, code_verifier:)
      rescue TokenError => e
        raise LoginError, e.message
      end

      def configured_params(params)
        names = params.to_h { |name, value| [name.to_s, value] }
        overlap = names.keys & PROTOCOL_PARAMS
        raise ArgumentError, "params cannot set #{overlap.join(', ')}" unless overlap.empty?

        names.freeze
      end

      def checked_return_to(value)
        return value if safe_path?(value)

        raise ArgumentError, "return_to_default must be a path of this site"
      end

      def safe_path?(value) = value.is_a?(String) && SAFE_PATH.match?(value)

      def check_extra_params!(extra_params)
        overlap = extra_params.keys.map(&:to_s) & GENERATED_PARAMS
        raise ArgumentError, "extra_params cannot set #{overlap.join(', ')}" unless overlap.empty?
      end

      def remember(session, state:, pkce:, return_to:, extra_state:, requirements:)
        session[@session_key] = {
          "provider" => @provider, "state" => state, "code_verifier" => pkce&.verifier,
          "return_to" => safe_path?(return_to) ? return_to : @return_to_default,
          "extra_state" => extra_state.to_h { |name, value| [name.to_s, value] }, "requirements" => requirements,
          "created_at" => @clock.now.to_i
        }
      end

      # Provider params lose to the request's, and both lose to the protocol's (generated last).
      def request_params(state, pkce, extra_params, request)
        scopes = request.scopes || @scopes
        params = @params.merge(extra_params.to_h { |name, value| [name.to_s, value] }).merge(request.query_params)
        params[PROMPT] ||= PROMPT_CONSENT if scopes.include?(OFFLINE_ACCESS)
        params.merge(generated_params(state, pkce, scopes))
      end

      def generated_params(state, pkce, scopes)
        generated = { "response_type" => RESPONSE_TYPE, "client_id" => @client_id, "redirect_uri" => @redirect_uri,
                      "state" => state }
        generated["scope"] = scopes.join(@scope_separator) if scopes.any?
        generated["response_mode"] = @response_mode if @response_mode
        generated.merge(pkce_params(pkce))
      end

      def pkce_params(pkce)
        return {} unless pkce

        { "code_challenge" => pkce.challenge, "code_challenge_method" => pkce.challenge_method }
      end

      def authorize_url(params)
        uri = URI(@authorize_url)
        uri.query = [uri.query, URI.encode_www_form(params)].compact.join("&")
        uri.to_s
      end

      def check_pending!(pending, state)
        raise LoginError, "no login is waiting for this callback" unless pending.is_a?(Hash)
        raise LoginError, "login belongs to another provider" unless pending["provider"] == @provider
        raise LoginError, "login has expired" if @clock.now.to_i - pending["created_at"] > @state_ttl
        raise LoginError, "state does not match" unless state.is_a?(String) && same_state?(state, pending["state"])
      end

      def same_state?(given, expected) = Rack::Utils.secure_compare(given, expected)

      # The provider's error code is the only part of the callback that reaches the message. The state is already
      # checked here, so the login's return_to goes with the error.
      def check_provider_error!(params, pending)
        return unless params.key?("error")

        code = provider_error_code(params["error"])
        reason = "provider refused the login: #{code || UNKNOWN_ERROR}"
        raise ProviderError.new(reason, code: code, return_to: pending["return_to"])
      end

      def provider_error_code(value)
        value if value.is_a?(String) && ERROR_CODE.match?(value)
      end

      def callback_code(params)
        code = params["code"]
        return code if code.is_a?(String) && !code.empty?

        raise LoginError, "callback has no authorization code"
      end
    end
  end
end
