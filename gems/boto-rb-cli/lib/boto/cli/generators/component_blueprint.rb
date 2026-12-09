# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # A component: its class with one selector and its states in components/, the template beside its mirror in
      # views/_components/ (the private folder that is not a page) and the test of the component.
      class ComponentBlueprint < Blueprint
        KIND = "component"
        COMPONENTS_MODULE = "Components"
        COMPONENTS_FOLDER = ProjectLayout::COMPONENTS_FOLDER
        SELECTOR_PREFIX = "boto-"
        # A custom element name reads with hyphens: stock_badge becomes boto-stock-badge.
        WORD_SEPARATOR = "_"
        TAG_SEPARATOR = "-"
        STATE_MACRO = "state"
        TEMPLATE = "template.html.erb"
        TEMPLATE_SUFFIX = ".html.erb"

        # source: the constant of the endpoint the component mounts from, nil for a component without one.
        def initialize(name:, namespace:, fields:, layout:, source: nil)
          @source = source
          super(KIND, name: name, fields: fields, namespace: "#{namespace}::#{COMPONENTS_MODULE}", layout: layout)
        end

        def files(with_test:) = [*super, template_file]

        private

        def template_file
          path = File.join(@layout.folder(ProjectLayout::VIEWS_KIND), COMPONENTS_FOLDER,
                           "#{item.relative_path}#{TEMPLATE_SUFFIX}")
          GeneratedFile.new(path: path, content: render(TEMPLATE))
        end

        def locals
          super.merge(
            selector: "#{SELECTOR_PREFIX}#{item.relative_path.tr(WORD_SEPARATOR, TAG_SEPARATOR)}",
            test_name: item.relative_path, states: fields.map { _1.declaration(STATE_MACRO) }, source: @source
          )
        end
      end
    end
  end
end
