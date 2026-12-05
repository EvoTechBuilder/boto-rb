# frozen_string_literal: true

require "test_helper"
require "support/web_warnings_helpers"

class Boto::CLI::Warnings::ViewRouteTest < Minitest::Test
  include WebWarningsHelpers

  PAGE = "class Painel::Home::Index < Boto::PageEndpoint\nend\n"
  ROUTED_PAGE = "class Painel::Home::Index < Boto::PageEndpoint\n  get \"/\"\nend\n"

  def test_a_page_without_a_route_is_pointed_out_with_its_file
    warnings = warnings_for("endpoints/home/index.rb" => PAGE)

    assert_equal 1, warnings.size
    assert_includes warnings.first, "painel: endpoints/home/index.rb defines a view without a route"
  end

  def test_a_page_with_a_get_route_is_not_pointed_out
    assert_empty warnings_for("endpoints/home/index.rb" => ROUTED_PAGE)
  end

  def test_a_page_with_another_verb_has_a_route_too
    assert_empty warnings_for("endpoints/orders/create.rb" => "class X < Boto::PageEndpoint\n  post \"/orders\"\nend\n")
  end

  def test_a_component_needs_no_route
    assert_empty warnings_for("components/cart.rb" => "class Painel::Components::Cart < Boto::Component\nend\n")
  end

  def test_an_endpoint_that_is_not_a_page_needs_no_route_here
    assert_empty warnings_for("endpoints/users.rb" => "class Painel::Users < Boto::Endpoint\nend\n")
  end

  private

  def warnings_for(files)
    with_web_project(files) do |layout, dir|
      source = Boto::CLI::Warnings::ViewSource.new(layout, dir: dir)
      Boto::CLI::Warnings::ViewRoute.new(project: PROJECT, source: source).warnings
    end
  end
end
