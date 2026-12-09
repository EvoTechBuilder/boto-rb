# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: an endpoint that reads or writes a cookie it does not declare raises on the first
      # request in development and test, so this points it out before the boot. Only warns; the check still passes.
      class UndeclaredCookie
        GET_CALL = :get_cookie
        DECLARATIONS = { get_cookie: "cookie", set_cookie: "sets_cookie", delete_cookie: "sets_cookie" }.freeze
        MESSAGE = "%<project>s: %<file>s:%<line>d uses the cookie :%<name>s, which the endpoint does not declare " \
                  "(add `%<declaration>s :%<name>s` to the class)"

        # endpoints: the CookieEndpoint facts of the project.
        def initialize(project:, endpoints:)
          @project = project
          @endpoints = endpoints
        end

        def warnings
          @endpoints.flat_map { |endpoint| undeclared(endpoint) }
        end

        private

        def undeclared(endpoint)
          endpoint.usages.reject { declared?(endpoint, _1) }.map do |usage|
            format(MESSAGE, project: @project, file: endpoint.file, line: usage.line, name: usage.name,
                            declaration: DECLARATIONS.fetch(usage.call))
          end
        end

        def declared?(endpoint, usage)
          return endpoint.reads.include?(usage.name) if usage.call == GET_CALL

          endpoint.writes.key?(usage.name)
        end
      end
    end
  end
end
