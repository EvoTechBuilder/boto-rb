# frozen_string_literal: true

module Boto
  module OAuth2
    # `oauth2_token(:estoque)` in endpoints, operations and middlewares: the cached access token of a client of the
    # project's :oauth2_clients plugin. Included by lib/boto/oauth2.rb, as Boto::Storage::Helpers is by boto-rb-storage.
    module Accessors
      PLUGIN = :oauth2_clients
      NO_PLUGIN_MESSAGE = "%<project>s has no oauth2 clients: add plugin.use :oauth2_clients"

      def self.token(context, name)
        plugin = context.plugin(PLUGIN) or raise KeyError, format(NO_PLUGIN_MESSAGE, project: context.name)

        plugin.client(name).token
      end

      private

      def oauth2_token(name) = Accessors.token(self.class.project_app, name)
    end
  end
end
