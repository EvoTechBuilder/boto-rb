# frozen_string_literal: true

module Boto
  module Oidc
    # What an endpoint does with oidc: the login of a provider (authorization_url, complete, refresh) and the
    # session of the signed-in user (sign_in, sign_out). It reads the request's session Hash and the plugin's
    # providers; it is built once per request, so the identity completed by complete is the one sign_in stores.
    class Session
      TOKEN_FIELDS = %i[access_token refresh_token id_token expires_at].freeze
      RENEWED_FIELDS = %i[access_token refresh_token expires_at].freeze
      UNKNOWN_PROVIDER = "unknown OpenID provider %<provider>s"
      NOT_READY = "OpenID provider %<provider>s is not loaded yet; try again later"
      NO_IDENTITY = "sign_in needs a login completed in this request: call oidc.complete first"
      NO_KEEP_TOKENS = "refresh needs keep_tokens: true for provider %<provider>s"
      NO_LOGIN = "no login of provider %<provider>s is signed in"
      NO_REFRESH_TOKEN = "the signed-in login of provider %<provider>s has no refresh_token"
      NO_HINT_TOKENS = "id_token_hint: :session needs keep_tokens: true for provider %<provider>s"
      NO_HINT_ID_TOKEN = "id_token_hint: :session needs the id_token of the login signed in for provider %<provider>s"
      REVOKE_FAILED = "oidc %<provider>s: the refresh_token was not revoked (%<error>s); the logout goes on"
      SESSION_HINT = :session

      def initialize(plugin:, session:, script_name: "")
        @plugin = plugin
        @session = session
        @script_name = script_name
        @identity = nil
      end

      # request takes the per-request parameters (prompt, login_hint, acr_values, claims...). id_token_hint: :session
      # sends the id_token kept for the login signed in with this provider.
      def authorization_url(provider, return_to: nil, **request)
        login_for(provider).authorization_url(@session, return_to:, **hint_for(provider, request))
      end

      def complete(provider, **params)
        @identity = login_for(provider).complete(@session, params.transform_keys(&:to_s).compact)
      end

      def sign_in(**data)
        identity = @identity or raise(ArgumentError, NO_IDENTITY)
        fields = data.merge(provider: identity.provider, issuer: identity.issuer, subject: identity.subject)
        fields[:tokens] = stored_tokens(identity.tokens) if identity.tokens&.any?
        session_login.sign_in(@session, **fields)
      end

      # With provider, the URL of its end session when the discovery announces one, else the local path. The id_token
      # is read before the session is cleared.
      def sign_out(provider: nil, return_to: nil)
        logout = provider && logout_for(provider)
        login = provider && current_login(provider)
        revoke_refresh_token(provider, login) if login
        id_token = logout && login&.dig("tokens", "id_token")
        path = session_login.sign_out(@session, return_to:) || @plugin.return_to_default
        logout ? logout.url(return_to: path, id_token:) : path
      end

      # Renews the access token kept in the session. The refresh_token stays when the provider sends none back.
      def refresh(provider)
        loaded = loaded_for(provider)
        raise RefreshError, format(NO_KEEP_TOKENS, provider:) unless slot_for(provider).keeps_tokens?

        login = signed_in(provider)
        fresh = loaded.token_request.refresh(refresh_token: refresh_token_of(login, provider))
        id_token = refreshed_id_token(loaded, login, fresh)
        @session[@plugin.session_key] = login.merge("tokens" => renewed_tokens(login["tokens"], fresh, id_token))
        fresh
      end

      private

      # A provider that is not loaded yet answers 503: the slot retries its load first when one is due.
      def login_for(provider)
        slot_for(provider).login or raise(Boto::Error::ServiceUnavailable, format(NOT_READY, provider:))
      end

      def loaded_for(provider)
        slot_for(provider).loaded or raise(Boto::Error::ServiceUnavailable, format(NOT_READY, provider:))
      end

      def slot_for(provider)
        @plugin.slot(provider) or raise(Boto::Error::NotFound, format(UNKNOWN_PROVIDER, provider:))
      end

      def session_login = @plugin.session_login

      def hint_for(provider, request)
        return request unless request[:id_token_hint] == SESSION_HINT

        request.merge(id_token_hint: kept_id_token(provider))
      end

      def kept_id_token(provider)
        raise ArgumentError, format(NO_HINT_TOKENS, provider:) unless slot_for(provider).keeps_tokens?

        current_login(provider)&.dig("tokens", "id_token") or raise(ArgumentError, format(NO_HINT_ID_TOKEN, provider:))
      end

      def signed_in(provider)
        current_login(provider) or raise(RefreshError, format(NO_LOGIN, provider:))
      end

      def current_login(provider)
        login = session_login.current(@session)
        login if login && login["provider"] == provider.to_s
      end

      # A provider that is not loaded yet, or an OAuth 2.0 one (no discovery), has no end session: the logout is local.
      def logout_for(provider)
        slot = slot_for(provider)
        loaded = slot.loaded
        endpoint = loaded.document.end_session_endpoint if loaded.respond_to?(:document)
        endpoint && Logout.new(config: slot.config, endpoint:, script_name: @script_name)
      end

      # Runs before the session is cleared, so the refresh_token is still there. A failure is logged by its class only:
      # the message of a refused revocation must not carry the token, and the logout goes on either way.
      def revoke_refresh_token(provider, login)
        token = login.dig("tokens", "refresh_token")
        revocation = revocation_for(provider)
        revocation.revoke(token) if token && revocation
      rescue StandardError => e
        @plugin.log.puts(format(REVOKE_FAILED, provider:, error: e.class))
      end

      def revocation_for(provider)
        slot = slot_for(provider)
        return unless slot.keeps_tokens? && slot.loaded.respond_to?(:revocation)

        slot.loaded.revocation
      end

      def refresh_token_of(login, provider)
        login.dig("tokens", "refresh_token") or raise(RefreshError, format(NO_REFRESH_TOKEN, provider:))
      end

      # The id_token a refresh answers is checked against the login's, and replaces it only when it passes. A refresh
      # that answers none, or an OAuth 2.0 provider (no id_token in its Loaded), keeps the one signed in.
      def refreshed_id_token(loaded, login, fresh)
        return unless fresh.id_token && loaded.respond_to?(:id_token)

        IdToken::RefreshCheck.new(loaded.id_token).verify(fresh.id_token, login.dig("tokens", "id_token"))
        fresh.id_token
      rescue Boto::OAuth2::LoginError => e
        raise RefreshError, e.message
      end

      def renewed_tokens(old, fresh, id_token)
        renewed = fresh.to_h.slice(*RENEWED_FIELDS)
        renewed[:id_token] = id_token if id_token
        (old || {}).merge(stored_tokens(renewed))
      end

      # The session holds JSON values only, so the expiry instant is kept as epoch seconds.
      def stored_tokens(tokens)
        tokens.to_h.slice(*TOKEN_FIELDS).compact.to_h do |name, value|
          [name.to_s, value.is_a?(Time) ? value.to_i : value]
        end
      end
    end
  end
end
