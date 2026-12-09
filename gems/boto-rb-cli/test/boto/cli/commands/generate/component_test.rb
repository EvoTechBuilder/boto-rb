# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateComponentTest < Minitest::Test
  include GenerateCommandHelpers

  WEB_PROJECT = "painel"
  COMPONENT_PATH = "apps/painel/src/components/cart.rb"
  COMPONENT_TEMPLATE_PATH = "apps/painel/src/views/_components/cart.html.erb"
  COMPONENT_TEST_PATH = "apps/painel/test/components/cart_test.rb"

  def setup
    super
    Boto::CLI::Commands::Add.new(["web", WEB_PROJECT], cwd: @dir, out: @out, err: @err).call
  end

  def test_component_declares_its_selector_and_its_typed_states
    generate(%w[component painel cart name:string{40}? count:integer --skip-tests])

    assert_equal <<~RUBY, read(COMPONENT_PATH)
      # frozen_string_literal: true

      class Painel::Components::Cart < Boto::Component
        selector "boto-cart"
        state :name, String, required: false, max: 40
        state :count, Integer
      end
    RUBY
  end

  def test_a_name_with_underscores_gets_a_hyphenated_selector
    generate(%w[component painel stock_badge --skip-tests])

    assert_includes read(COMPONENT_PATH.sub("cart", "stock_badge")), 'selector "boto-stock-badge"'
  end

  def test_component_lives_in_components_and_its_template_in_views_components
    generate(%w[component painel cart --skip-tests])

    assert File.exist?(File.join(@dir, COMPONENT_PATH))
    assert_equal "<div></div>\n", read(COMPONENT_TEMPLATE_PATH)
  end

  def test_component_writes_its_test_under_the_components_test_folder
    generate(%w[component painel cart])

    assert_includes read(COMPONENT_TEST_PATH), "class Painel::Components::CartTest < Minitest::Test\n"
    assert_includes read(COMPONENT_TEST_PATH), "def test_cart\n"
  end

  def test_component_refuses_a_folder_in_its_name
    error = assert_raises(Boto::CLI::Error) { generate(%w[component painel forms/field --skip-tests]) }

    assert_includes error.message, "component names are flat"
  end

  def test_component_refuses_a_reference_as_a_state
    error = assert_raises(Boto::CLI::Error) { generate(%w[component painel cart owner:references]) }

    assert_includes error.message, "references only applies to model"
  end

  def test_component_with_source_declares_the_endpoint_and_mount
    generate(%w[endpoint painel orders/show get /orders/:id --skip-tests])
    generate(%w[component painel cart --source orders/show --skip-tests])

    assert_equal <<~RUBY, read(COMPONENT_PATH)
      # frozen_string_literal: true

      class Painel::Components::Cart < Boto::Component
        selector "boto-cart"
        source Painel::Orders::Show

        def mount(value)
          raise NotImplementedError, "Painel::Components::Cart#mount"
        end
      end
    RUBY
  end

  def test_component_source_must_be_an_endpoint_of_the_project
    error = assert_raises(Boto::CLI::Error) { generate(%w[component painel cart --source orders/show --skip-tests]) }

    assert_includes error.message, %(unknown endpoint "orders/show" for --source)
    refute File.exist?(File.join(@dir, COMPONENT_PATH))
  end

  def test_component_refuses_a_project_that_is_not_web
    error = assert_raises(Boto::CLI::Error) { generate(%w[component catalogo cart --skip-tests]) }

    assert_includes error.message, "views and components are only generated for web projects"
  end
end
