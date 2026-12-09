# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # A page as `boto g view` writes it: the view and, when its endpoint is new, the endpoint with its schema and a
      # test that calls the endpoint directly. Without an endpoint only the view is written.
      class PageBlueprint
        ENDPOINT_TEST_KIND = "view"
        ENDPOINT_TEST_TEMPLATE = "endpoint_test.rb.erb"
        PARAM_VALUE = "1"

        attr_reader :view

        def initialize(view:, layout:, endpoint: nil, schema: nil)
          @view = view
          @layout = layout
          @endpoint = endpoint
          @schema = schema
        end

        def constant = view.constant

        def files(with_test:)
          return view.files(with_test: with_test) unless @endpoint

          [*endpoint_files(with_test), *view.files(with_test: with_test)]
        end

        def report = @endpoint ? @endpoint.report : []

        private

        def endpoint_files(with_test)
          [*@endpoint.files(with_test: false), *(endpoint_test if with_test), *@schema.files(with_test: false)]
        end

        def endpoint_test
          path = File.join(Blueprint::TEST_DIR, @layout.test_folder(:endpoints),
                           "#{@endpoint.item.relative_path}#{Blueprint::TEST_SUFFIX}.rb")
          content = Blueprint.render(ENDPOINT_TEST_KIND, ENDPOINT_TEST_TEMPLATE, endpoint_locals)
          GeneratedFile.new(path: path, content: content)
        end

        def endpoint_locals
          {
            constant: @endpoint.constant,
            test_class: "#{@endpoint.constant}#{Blueprint::TEST_CLASS_SUFFIX}",
            test_name: @endpoint.item.relative_path.tr("/", "_"),
            arguments: @endpoint.route.param_names.map { "#{_1}: #{PARAM_VALUE}" }.join(", ")
          }
        end
      end
    end
  end
end
