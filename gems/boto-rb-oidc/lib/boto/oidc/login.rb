# frozen_string_literal: true

require "securerandom"

module Boto
  module Oidc
    # The login of one provider, from the redirect to the provider to the Identity. A Loaded of an OIDC provider is
    # checked by its id_token; a Loaded of an oauth2: provider is identified by its profile. complete takes the
    # callback's params as a Hash: the query string, or the body of the POST when response_mode is :form_post.
    class Login
      # The login options come from the provider config, which the caller reads: issuer is the fixed issuer that the
      # callback's iss must match (nil for issuer_template, which is checked after the id_token). claims_request is the
      # ClaimsRequest of the provider, asked in every redirect unless the request brings its own claims.
      DEFAULT_OPTIONS = {
        nonce: true, max_age: nil, userinfo: false, keep_tokens: false, issuer: nil, claims_request: nil
      }.freeze

      # http is the client for the userinfo endpoint, needed only with userinfo: true.
      def initialize(provider:, loaded:, options: {}, http: nil, random: SecureRandom)
        @options = DEFAULT_OPTIONS.merge(checked_options(options)).freeze
        @flow = build_flow(provider.to_s, loaded, http, random)
      end

      # request holds the per-request parameters of the redirect (prompt, login_hint...): see AuthorizationRequest.
      def authorization_url(session, return_to: nil, **request)
        @flow.authorization_url(session, return_to:, **request)
      end

      def complete(session, params) = @flow.complete(session, params)

      private

      def checked_options(options)
        unknown = options.keys - DEFAULT_OPTIONS.keys
        raise ArgumentError, "unknown login option #{unknown.first}" unless unknown.empty?

        options
      end

      def build_flow(provider, loaded, http, random)
        case loaded
        when Oidc::ProviderConfig::Loaded
          OidcFlow.new(provider:, loaded:, options: @options, http:, random:)
        when OAuth2::ProviderConfig::Loaded
          ProfileFlow.new(provider:, loaded:, keep_tokens: @options[:keep_tokens])
        else
          raise ArgumentError, "loaded must come from a provider config"
        end
      end
    end
  end
end
