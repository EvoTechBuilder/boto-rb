# frozen_string_literal: true

module Boto
  module Web
    class Layouts
      # Rewrites the tags of a layout that name a registered component into a call that renders it on the server:
      # <kitchen-theme title="x"></kitchen-theme> becomes __boto_component("kitchen-theme", { title: "x" }, 0).
      # The index counts the tags of each selector in the layout, so the path of each one is fixed at boot.
      class ComponentTags
        TAG = %r{<(?<tag>[a-z][\w-]*)(?<attrs>(?:"[^"]*"|<%.*?%>|[^<>"])*)></\k<tag>>}m
        LITERAL = /\A(?:\s+[\w-]+="[^"]*")*\s*\z/
        ATTRIBUTE = /\s+([\w-]+)="([^"]*)"/
        ERB_CLOSE = "%>"
        ERB_CLOSE_ESCAPED = "%\\>"
        NOT_LITERAL = "the attributes of the %<tag>s tag in a layout must be literal, in double quotes, with no ERB"

        def initialize(registry)
          @registry = registry
        end

        # Returns the rewritten source and the selectors it renders, once each.
        def rewrite(source)
          counts = Hash.new(0)
          tags = []
          html = source.gsub(TAG) do
            match = Regexp.last_match
            selector = match[:tag]
            next match[0] unless @registry.component_for(selector)

            index = counts[selector]
            counts[selector] = index + 1
            tags << selector
            call(selector, match[:attrs], index)
          end
          [html, tags.uniq.freeze]
        end

        private

        def call(selector, attrs, index)
          "<%== __boto_component(#{selector.inspect}, #{inputs_literal(selector, attrs)}, #{index}) %>"
        end

        def inputs_literal(selector, attrs)
          raise Layouts::Error, format(NOT_LITERAL, tag: selector) unless literal?(attrs)

          pairs = attrs.scan(ATTRIBUTE).map { |name, value| "#{name.inspect}: #{value.inspect}" }
          "{ #{pairs.join(', ')} }".gsub(ERB_CLOSE, ERB_CLOSE_ESCAPED)
        end

        def literal?(attrs) = !attrs.include?("<%") && LITERAL.match?(attrs)
      end
    end
  end
end
