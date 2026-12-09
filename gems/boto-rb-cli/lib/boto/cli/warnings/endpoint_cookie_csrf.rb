# frozen_string_literal: true

require "set"

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a browser sends a cookie with any request to its site, so a form on another site can
      # make it change state here (CSRF) unless the project runs :csrf or the cookie is `same_site: :strict`. Only
      # warns; the check still passes.
      class EndpointCookieCsrf
        CSRF = :csrf
        STRICT = "strict"
        MESSAGE = "%<project>s: %<file>s:%<line>d changes state with %<verb>s and reads the cookie %<names>s, which a " \
                  "form on another site can send (add plugin.use :csrf, or sets_cookie with same_site: :strict)"

        # endpoints: the CookieEndpoint facts of the project; configuration: its production Boto::Configuration, nil
        # when unreadable (then there is nothing to say).
        def initialize(project:, endpoints:, configuration:)
          @project = project
          @endpoints = endpoints
          @configuration = configuration
        end

        def warnings
          return [] unless @configuration && !@configuration.declared?(CSRF)

          strict = strict_cookies
          @endpoints.filter_map { warning_for(_1, strict) }
        end

        private

        # The cookies some endpoint of the project writes with same_site: :strict; the browser keeps them off other sites.
        def strict_cookies
          @endpoints.flat_map { |endpoint| endpoint.writes.select { |_, same_site| same_site == STRICT }.keys }.to_set
        end

        def warning_for(endpoint, strict)
          return unless endpoint.unsafe?

          unprotected = endpoint.reads.reject { strict.include?(_1) }
          return if unprotected.empty?

          format(MESSAGE, project: @project, file: endpoint.file, line: endpoint.verb_line, verb: endpoint.verb.upcase,
                          names: unprotected.map { ":#{_1}" }.join(", "))
        end
      end
    end
  end
end
