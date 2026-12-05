# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # A component: its class with one selector and its states, the template beside it and its test. Components
      # live in views/_components/, the private folder that is not a page.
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

        def initialize(name:, namespace:, fields:, layout:)
          super(KIND, name: name, fields: fields, namespace: "#{namespace}::#{COMPONENTS_MODULE}", layout: layout)
        end

        def files(with_test:) = [*super, template_file]

        private

        def folder = File.join(super, COMPONENTS_FOLDER)

        def template_file
          path = File.join(folder, "#{item.relative_path}#{TEMPLATE_SUFFIX}")
          GeneratedFile.new(path: path, content: render(TEMPLATE))
        end

        def test_file
          name = "#{item.relative_path}#{TEST_SUFFIX}.rb"
          GeneratedFile.new(path: File.join(TEST_DIR, @layout.test_folder(:views), COMPONENTS_FOLDER, name),
                            content: render(TEST_TEMPLATE))
        end

        def locals
          super.merge(
            selector: "#{SELECTOR_PREFIX}#{item.relative_path.tr(WORD_SEPARATOR, TAG_SEPARATOR)}", test_name: item.relative_path,
            states: fields.map { _1.declaration(STATE_MACRO) }
          )
        end
      end
    end
  end
end
