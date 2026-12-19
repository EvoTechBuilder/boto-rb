# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # The login of `boto g oidc-login`: the start, the callback and the logout, three endpoints under sessions/, each
      # with its test. The provider is the name the project declared with plugin.use :oidc.
      class OidcLoginBlueprint
        KIND = "oidc_login"
        SESSIONS_FOLDER = "sessions"
        ENDPOINTS = %w[start callback destroy].freeze
        SOURCE_SUFFIX = ".rb"
        TEST_SUFFIX = "_test.rb"

        def initialize(namespace:, layout:, provider:)
          @namespace = namespace
          @layout = layout
          @provider = provider
        end

        def constant = "#{@namespace}::#{SESSIONS_FOLDER.capitalize}"

        def files(with_test:) = ENDPOINTS.flat_map { endpoint_files(it, with_test: with_test) }

        private

        def endpoint_files(name, with_test:)
          path = File.join(@layout.folder(:endpoints), SESSIONS_FOLDER, "#{name}#{SOURCE_SUFFIX}")
          source = GeneratedFile.new(path: path, content: render("#{name}#{SOURCE_SUFFIX}.erb"))
          return [source] unless with_test

          [source, test_file(name)]
        end

        def test_file(name)
          path = File.join(Blueprint::TEST_DIR, @layout.test_folder(:endpoints), SESSIONS_FOLDER,
                           "#{name}#{TEST_SUFFIX}")
          GeneratedFile.new(path: path, content: render("#{name}#{TEST_SUFFIX}.erb"))
        end

        def render(template) = Blueprint.render(KIND, template, locals)

        def locals
          { namespace: @namespace, provider: @provider }
        end
      end
    end
  end
end
