# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a <form> that starts the :oidc login. The :secure_headers' form-action 'self' blocks
      # the redirect to the provider, so the login starts from a link (GET /login/:provider). Only warns.
      class OidcLoginForm
        OIDC = :oidc
        # The action of a form on the line, quoted with " or '.
        FORM_ACTION = /<form\b.*?\baction=(["'])(.*?)\1/i
        # The login route, bare or after an ERB output such as the script name.
        LOGIN_ROUTE = %r{(?:\A|%>)/login(?:/|\z)}
        MESSAGE = "%<project>s: %<file>s:%<line>d starts the login with a <form>; form-action 'self' blocks the " \
                  "redirect to the provider, so link to the login route with <a href=\"/login/...\">"

        # configuration: the project's production Boto::Configuration; nil when it could not be evaluated.
        def initialize(project:, source:, configuration:)
          @project = project
          @source = source
          @configuration = configuration
        end

        def warnings
          return [] unless @configuration&.declared?(OIDC)

          @source.templates.flat_map { warnings_for(it) }
        end

        private

        def warnings_for(relative)
          @source.read(relative).each_line.with_index(1).filter_map do |line, number|
            action = FORM_ACTION.match(line)&.[](2)
            next unless action && LOGIN_ROUTE.match?(action)

            format(MESSAGE, project: @project, file: relative, line: number)
          end
        end
      end
    end
  end
end
