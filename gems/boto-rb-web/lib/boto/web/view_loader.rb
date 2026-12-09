# frozen_string_literal: true

module Boto
  module Web
    # Loads a page from its snapshot. Only the pages of the registry are loaded: a component's snapshot is not a page,
    # nor is an endpoint view's (its actions come in task 5), and a class the registry does not know is refused even
    # when its snapshot is signed.
    class ViewLoader
      def initialize(snapshot:, registry:)
        @snapshot = snapshot
        @registry = registry
      end

      def call(token, changed: {})
        view = @snapshot.load(token, changed:)
        raise Snapshot::Invalid, "#{view.class.name} is not a page of this project" unless @registry.pages.include?(view.class)

        view
      end
    end
  end
end
