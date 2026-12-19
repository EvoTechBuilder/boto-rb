# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # What `boto g oidc-login` needs in the project before it writes the login: the gem in its Gemfile, the :sessions
      # plugin and the :oidc plugin that declares the provider.
      class OidcLoginRequirements
        GEM = "boto-rb-oidc"
        SESSIONS = :sessions
        OIDC = :oidc
        PROVIDER_PATTERN = /\A[a-z][a-z0-9_]*\z/
        GEM_MESSAGE = %(%<project>s does not declare gem "boto-rb-oidc" in its Gemfile (add it, then run boto bundle))
        SESSIONS_MESSAGE = "%<project>s has no :sessions (add plugin.use :sessions to its config/plugins.rb)"
        OIDC_MESSAGE = "%<project>s has no :oidc plugin (declare the provider %<provider>s with plugin.use :oidc " \
                       "in its config/plugins.rb)"
        PROVIDER_MESSAGE = "provider names are lowercase words, e.g. corp (got %<provider>s)"

        def initialize(project:, folder:, project_gemfile:)
          @project = project
          @folder = folder
          @project_gemfile = project_gemfile
        end

        def check!(provider)
          raise Error, format(PROVIDER_MESSAGE, provider: provider) unless PROVIDER_PATTERN.match?(provider)
          raise Error, format(GEM_MESSAGE, project: @project.name) unless @project_gemfile.declares?(GEM)
          raise Error, format(SESSIONS_MESSAGE, project: @project.name) unless @folder.plugin_enabled?(SESSIONS)

          return if @folder.plugin_enabled?(OIDC)

          raise Error, format(OIDC_MESSAGE, project: @project.name, provider: provider)
        end
      end
    end
  end
end
