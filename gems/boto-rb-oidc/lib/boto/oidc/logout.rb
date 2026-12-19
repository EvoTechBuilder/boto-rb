# frozen_string_literal: true

module Boto
  module Oidc
    # The RP-initiated logout of one provider: the URL of its end_session_endpoint with the client_id, the
    # id_token_hint (when the id_token was kept) and where the provider sends the user back.
    class Logout
      PARAM_SEPARATOR = "&"

      def initialize(config:, endpoint:, script_name: "")
        @config = config
        @endpoint = endpoint
        @script_name = script_name
      end

      def url(return_to:, id_token: nil)
        uri = URI(@endpoint)
        uri.query = [uri.query, URI.encode_www_form(params(return_to:, id_token:))].compact.join(PARAM_SEPARATOR)
        OAuth2::ExternalUrl.build(uri)
      end

      private

      def params(return_to:, id_token:)
        query = { client_id: @config.option(:client_id), post_logout_redirect_uri: post_logout_uri(return_to) }
        id_token ? query.merge(id_token_hint: id_token) : query
      end

      # The provider only accepts an absolute URL, so the return path is joined to the origin of the configured
      # redirect_uri; an explicit post_logout_redirect_uri option wins.
      def post_logout_uri(return_to)
        @config.option(:post_logout_redirect_uri) ||
          URI.join(@config.option(:redirect_uri), "#{@script_name}#{return_to}").to_s
      end
    end
  end
end
