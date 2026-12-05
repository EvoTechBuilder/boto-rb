# frozen_string_literal: true

module Boto
  module Web
    class Layouts
      # Where a layout's code runs: the page's title, boto_head and the helpers the project's templates can call.
      class Context
        include Helpers

        attr_reader :title

        def initialize(title:, head:, helpers:)
          @title = title
          @head = head
          helpers.each { extend(_1) }
        end

        def boto_head = @head

        # The compiled layout runs here, so its yield is the block given to Layouts#render: the page's HTML.
        def render(code, &) = instance_eval(code)
      end
    end
  end
end
