# frozen_string_literal: true

module Boto
  module Web
    # The declarations a view's endpoint-like class copies at boot (ViewAction, EventsEndpoint). The route is left out:
    # the entry the extension registers names the route, so the copy is never routed.
    module Mirror
      DECLARATIONS = %i[@params @skipped_plugins @authentication @authorization @rate_limit_rule @middlewares].freeze

      module_function

      # A view's declarations come from the endpoint it mirrors; a page keeps its own (see PageEndpoint).
      def source(view) = view < Boto::View ? view.endpoint : view

      def copy(klass, source)
        DECLARATIONS.each { |ivar| klass.instance_variable_set(ivar, source.instance_variable_get(ivar)) }
        klass
      end
    end
  end
end
