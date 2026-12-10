# frozen_string_literal: true

module Boto
  module Web
    class Layouts
      # Where a layout's code runs: the page's title, boto_head, the request's cookies and csrf token, the components
      # the layout renders, and the helpers the project's templates can call. Layouts builds a subclass per project
      # with the helpers and the compiled layouts (see Layouts#context).
      class Context
        include Helpers

        LAYOUT_ATTRIBUTES = Html.attr("data-layout", "").freeze

        attr_reader :title

        def initialize(title:, head:, asset_path:, invoker: nil, renderer: nil)
          @title = title
          @head = head
          @asset_path = asset_path
          @invoker = invoker
          @renderer = renderer
        end

        def boto_head = @head

        def asset_path(name) = @asset_path.call(name)

        # Without a request (a test), there are no cookies to read.
        def cookies = @invoker ? @invoker.cookies : RequestCookies::NONE

        def csrf_token = @invoker&.csrf_token

        # The component of a layout tag: the same root a child of the view gets, with data-layout to tell it apart.
        def __boto_component(selector, inputs, index)
          @renderer.render_child(@renderer.component_for(selector), inputs:, tag: selector,
                                                                    path: "#{selector}:#{index}",
                                                                    attrs: LAYOUT_ATTRIBUTES, invoker: @invoker)
        end
      end
    end
  end
end
