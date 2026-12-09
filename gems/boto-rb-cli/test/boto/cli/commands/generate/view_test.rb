# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateViewTest < Minitest::Test
  include GenerateCommandHelpers

  WEB_PROJECT = "painel"
  ENDPOINT_PATH = "apps/painel/src/endpoints/orders/index.rb"
  SCHEMA_PATH = "apps/painel/src/schemas/orders/index_schema.rb"
  VIEW_PATH = "apps/painel/src/views/orders/index.rb"
  VIEW_TEMPLATE_PATH = "apps/painel/src/views/orders/index.html.erb"
  VIEW_TEST_PATH = "apps/painel/test/views/orders/index_test.rb"
  ENDPOINT_TEST_PATH = "apps/painel/test/endpoints/orders/index_test.rb"
  SHOW_PATH = "apps/painel/src/endpoints/orders/show.rb"

  def setup
    super
    Boto::CLI::Commands::Add.new(["web", WEB_PROJECT], cwd: @dir, out: @out, err: @err).call
  end

  def test_view_writes_the_endpoint_with_its_schema_and_the_view_that_mounts_it
    generate(%w[view painel orders/index --skip-tests])

    assert_equal <<~RUBY, read(ENDPOINT_PATH)
      # frozen_string_literal: true

      class Painel::Orders::Index < Boto::Endpoint
        get "/orders"
        returns Painel::Orders::IndexSchema

        def call
          raise NotImplementedError, "Painel::Orders::Index#call"
        end
      end
    RUBY
    assert_includes read(SCHEMA_PATH), "class Painel::Orders::IndexSchema < Boto::Schema\n"
    assert_equal <<~RUBY, read(VIEW_PATH)
      # frozen_string_literal: true

      class Painel::Views::Orders::Index < Boto::View
        # Gets what the endpoint returns, already serialized by its returns schema.
        def mount(value)
          raise NotImplementedError, "Painel::Views::Orders::Index#mount"
        end
      end
    RUBY
  end

  def test_view_show_deduces_the_route_and_its_integer_param_as_an_endpoint_does
    generate(%w[view painel orders/show --skip-tests])

    source = read(SHOW_PATH)
    assert_includes source, %(  get "/orders/:id"\n)
    assert_includes source, "  param :id, Integer\n"
  end

  def test_view_explicit_route_takes_the_typed_param_given_on_the_command
    generate(%w[view painel orders/show get /orders/:code code:string --skip-tests])

    assert_includes read(SHOW_PATH), "  param :code, String\n"
  end

  def test_view_writes_its_template_with_the_heading_of_its_name
    generate(%w[view painel orders/index --skip-tests])

    assert_equal "<h1>Orders Index</h1>\n", read(VIEW_TEMPLATE_PATH)
  end

  def test_view_with_tests_writes_the_endpoint_test_calling_call_directly
    generate(%w[view painel orders/index])

    assert_includes read(ENDPOINT_TEST_PATH), "class Painel::Orders::IndexTest < Minitest::Test\n"
    assert_includes read(ENDPOINT_TEST_PATH), "value = Painel::Orders::Index.new.call()\n"
  end

  def test_view_with_tests_writes_the_view_test_that_builds_and_renders_the_view
    generate(%w[view painel orders/index])

    source = read(VIEW_TEST_PATH)
    assert_includes source, "class Painel::Views::Orders::IndexTest < Minitest::Test\n"
    assert_includes source, "Boto::Component.render(Painel::Views::Orders::Index.build(nil))"
  end

  def test_view_skip_tests_writes_no_test_files
    generate(%w[view painel orders/index --skip-tests])

    refute File.exist?(File.join(@dir, VIEW_TEST_PATH))
    refute File.exist?(File.join(@dir, ENDPOINT_TEST_PATH))
    assert File.exist?(File.join(@dir, VIEW_PATH))
    assert File.exist?(File.join(@dir, VIEW_TEMPLATE_PATH))
  end

  def test_view_with_an_existing_endpoint_writes_only_the_view_and_its_tests
    generate(%w[endpoint painel orders/index get /orders --skip-tests])
    endpoint_before = read(ENDPOINT_PATH)

    generate(%w[view painel orders/index])

    assert_equal endpoint_before, read(ENDPOINT_PATH)
    refute File.exist?(File.join(@dir, SCHEMA_PATH))
    refute File.exist?(File.join(@dir, ENDPOINT_TEST_PATH))
    assert File.exist?(File.join(@dir, VIEW_PATH))
    assert File.exist?(File.join(@dir, VIEW_TEST_PATH))
  end

  def test_view_refuses_a_verb_other_than_get_and_writes_nothing
    error = assert_raises(Boto::CLI::Error) { generate(%w[view painel orders/create post /orders]) }

    assert_includes error.message, "views are pages: only get routes"
    refute File.exist?(File.join(@dir, "apps/painel/src/endpoints/orders/create.rb"))
    refute File.exist?(File.join(@dir, "apps/painel/src/views/orders/create.rb"))
  end

  def test_endpoint_in_a_web_project_stays_a_json_endpoint_beside_the_pages
    generate(%w[endpoint painel orders/export get /orders/export --skip-tests])

    assert_includes read("apps/painel/src/endpoints/orders/export.rb"), "< Boto::Endpoint\n"
  end

  def test_view_refuses_a_project_that_is_not_web
    error = assert_raises(Boto::CLI::Error) { generate(%w[view catalogo products/index]) }

    assert_includes error.message, "views and components are only generated for web projects"
    assert_includes error.message, "catalogo uses :webapi"
  end

  def test_source_only_applies_to_component
    error = assert_raises(Boto::CLI::Error) { generate(%w[view painel orders/index --source orders/index]) }

    assert_includes error.message, "--source only applies to component"
  end
end
