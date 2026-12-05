# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # A page: its endpoint class (Boto::PageEndpoint) with the route and params an endpoint would have, the template
      # in views/ at the path that mirrors it and the test of the route. Pages are GET only; the other verbs are
      # endpoints.
      class ViewBlueprint < Blueprint
        KIND = "view"
        PAGE_VERB = "get"
        PAGE_VERB_MESSAGE = "views are pages: only get routes (other verbs are endpoints, boto g endpoint)"
        TEMPLATE = "template.html.erb"
        TEMPLATE_SUFFIX = ".html.erb"
        PARAM_PLACEHOLDER = "1"

        attr_reader :route

        # route and fields come from the endpoint generator, so a view deduces its route and params the same way.
        def initialize(name:, namespace:, route:, fields:, layout:)
          raise Error, PAGE_VERB_MESSAGE unless route.verb == PAGE_VERB

          @route = route
          super(KIND, name: name, fields: fields, namespace: namespace, layout: layout)
        end

        def files(with_test:) = [*super, template_file]

        private

        def template_file
          path = File.join(@layout.folder(ProjectLayout::VIEWS_KIND), "#{item.relative_path}#{TEMPLATE_SUFFIX}")
          GeneratedFile.new(path: path, content: render(TEMPLATE))
        end

        def locals
          super.merge(
            verb: route.verb, path: route.path, params: fields, title: title, test_name: test_name,
            request_path: route.path.gsub(/:\w+/, PARAM_PLACEHOLDER), http_verb: route.verb.upcase
          )
        end

        # "orders/index" -> "Orders Index": the heading the template starts with.
        def title = item.segments.map { _1.tr("_", " ").capitalize }.join(" ")

        def test_name
          slug = route.path.downcase.gsub(/[^a-z0-9]+/, "_").delete_prefix("_").delete_suffix("_")
          [route.verb, slug].reject(&:empty?).join("_")
        end
      end
    end
  end
end
