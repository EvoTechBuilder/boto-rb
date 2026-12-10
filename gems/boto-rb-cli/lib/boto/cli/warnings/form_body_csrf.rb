# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: an endpoint that takes an HTML form body is open to CSRF when the project keeps
      # sessions without :csrf, or skips :csrf on it, because a form on another site can post it with the session
      # cookie. Only warns; the check still passes.
      class FormBodyCsrf
        SESSIONS = :sessions
        CSRF = :csrf
        MESSAGE = "%<project>s: %<endpoint>s takes an HTML form body (form: true) without :csrf, so a form on another " \
                  "site can post it with the session cookie (add plugin.use :csrf, or drop skip :csrf)"

        # endpoints: the app's endpoint classes; configuration: the production Boto::Configuration, nil when unreadable.
        def initialize(project:, endpoints:, configuration:)
          @project = project
          @endpoints = endpoints
          @configuration = configuration
        end

        def warnings
          return [] unless @configuration

          @endpoints.select { unprotected?(_1) }.map { format(MESSAGE, project: @project, endpoint: _1.name) }
        end

        private

        def unprotected?(endpoint)
          endpoint.form_body? && (sessions_without_csrf? || csrf_skipped?(endpoint))
        end

        def sessions_without_csrf? = @configuration.declared?(SESSIONS) && !@configuration.declared?(CSRF)

        def csrf_skipped?(endpoint) = @configuration.declared?(CSRF) && endpoint.skipped_plugins.include?(CSRF)
      end
    end
  end
end
