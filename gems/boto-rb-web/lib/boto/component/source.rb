# frozen_string_literal: true

module Boto
  class Component
    # The endpoint a component's mount takes its data from (proposal 0058). Each param of the mapping is either an input
    # of the component (a Symbol naming it) or a fixed value. The boot checks the declaration (see Web::SourceCheck).
    class Source < Data.define(:endpoint, :mapping)
      NO_INVOKER_MESSAGE = "this component has a source but no endpoint invoker: render it in a page of the app, " \
                           "or pass invoker: in a test"

      # The endpoint's serialized return, run with the params the inputs give. A Boto::Error of the call is raised as-is.
      def fetch(invoker, inputs)
        raise ArgumentError, NO_INVOKER_MESSAGE unless invoker

        invoker.call(endpoint, **params_for(inputs))
      end

      def params_for(inputs)
        mapping.to_h { |param, from| [param, from.is_a?(Symbol) ? inputs.fetch(from) : from] }
      end
    end
  end
end
