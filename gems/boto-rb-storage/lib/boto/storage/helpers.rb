# frozen_string_literal: true

module Boto
  module Storage
    # `storage` and `storage(:name)` in endpoints, operations and middlewares: the Handle of their project's storage
    # plugin. Included by lib/boto/storage.rb, as Boto::Repository::Accessors is by boto-rb-data.
    module Helpers
      private

      def storage(name = nil) = Boto::Storage.handle_of(self.class.project_app, name)
    end
  end
end
