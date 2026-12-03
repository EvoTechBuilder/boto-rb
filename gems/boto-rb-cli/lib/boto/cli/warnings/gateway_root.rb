# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: the gateway answers GET / (its status) before routing, so an endpoint on GET / in a
      # gateway project is never reached. Only warns; the check still passes.
      class GatewayRoot
        ROOT_ROUTE = ["GET", "/"].freeze
        MESSAGE = "%<project>s: an endpoint on GET / is never reached, the gateway answers GET / before routing " \
                  "(move it to another path)"

        # endpoints: the app's endpoints, each one answering to a [verb, path] route.
        def initialize(project:, endpoints:)
          @project = project
          @endpoints = endpoints
        end

        def warnings
          return [] unless @endpoints.any? { _1.route == ROOT_ROUTE }

          [format(MESSAGE, project: @project)]
        end
      end
    end
  end
end
