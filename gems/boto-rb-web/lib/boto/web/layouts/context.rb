# frozen_string_literal: true

module Boto
  module Web
    class Layouts
      # Where a layout's code runs: the page's title, boto_head and the helpers the project's templates can call.
      # Layouts builds a subclass per project with the helpers and the compiled layouts (see Layouts#context).
      class Context
        include Helpers

        attr_reader :title

        def initialize(title:, head:, asset_path:)
          @title = title
          @head = head
          @asset_path = asset_path
        end

        def boto_head = @head

        def asset_path(name) = @asset_path.call(name)
      end
    end
  end
end
