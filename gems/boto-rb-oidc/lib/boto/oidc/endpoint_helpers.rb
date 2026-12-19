# frozen_string_literal: true

module Boto
  module Oidc
    # `oidc` in endpoints: the Session of the project's :oidc plugin for this request. Included in Boto::Endpoint by
    # lib/boto/oidc.rb, as Boto::OAuth2::Accessors is included by lib/boto/oauth2.rb.
    module EndpointHelpers
      PLUGIN = :oidc
      NO_PLUGIN_MESSAGE = "%<project>s has no OpenID providers: add plugin.use :oidc"
      NO_SESSION_MESSAGE = "oidc needs plugin.use :sessions, so the request has a session"

      private

      def oidc
        @oidc ||= Session.new(plugin: oidc_plugin, session: oidc_session, script_name: env["SCRIPT_NAME"].to_s)
      end

      def oidc_plugin
        context = self.class.project_app
        context.plugin(PLUGIN) or raise(KeyError, format(NO_PLUGIN_MESSAGE, project: context.name))
      end

      def oidc_session
        env[Boto::Plugins::Sessions::SESSION_ENV] or raise(KeyError, NO_SESSION_MESSAGE)
      end
    end
  end
end
