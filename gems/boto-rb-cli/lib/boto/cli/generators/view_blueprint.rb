# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # A view: its class under views/ (the Views namespace), its template beside it and its test.
      class ViewBlueprint < Blueprint
        KIND = "view"
        VIEWS_MODULE = "Views"
        TEMPLATE = "template.html.erb"
        TEMPLATE_SUFFIX = ".html.erb"

        def initialize(name:, namespace:, layout:)
          super(KIND, name: name, fields: [], namespace: "#{namespace}::#{VIEWS_MODULE}", layout: layout)
        end

        def files(with_test:) = [*super, template_file]

        private

        def template_file
          path = File.join(folder, "#{item.relative_path}#{TEMPLATE_SUFFIX}")
          GeneratedFile.new(path: path, content: render(TEMPLATE))
        end

        def locals
          super.merge(title: title, test_name: item.relative_path.tr("/", "_"))
        end

        # "orders/index" -> "Orders Index": the heading the template starts with.
        def title = item.segments.map { _1.tr("_", " ").capitalize }.join(" ")
      end
    end
  end
end
