# frozen_string_literal: true

module Boto
  module Web
    # Loads a view from its snapshot. Only the views of the registry are loaded (the pages and the endpoint views): a
    # component's snapshot is not a view, and a class the registry does not know is refused even when its snapshot is
    # signed.
    class ViewLoader
      def initialize(snapshot:, registry:)
        @snapshot = snapshot
        @registry = registry
      end

      def call(token, changed: {}, invoker: nil)
        view = @snapshot.load(token, changed:, invoker:)
        return view if @registry.views.include?(view.class)

        raise Snapshot::Invalid, "#{view.class.name} is not a view of this project"
      end
    end
  end
end
