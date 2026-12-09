# frozen_string_literal: true

require "test_helper"
require "support/web_warnings_helpers"

class Boto::CLI::Warnings::ViewRouteTest < Minitest::Test
  include WebWarningsHelpers

  VIEW = "class Painel::Views::Home::Index < Boto::View\nend\n"
  ENDPOINT = "class Painel::Home::Index < Boto::Endpoint\nend\n"
  ROUTED_ENDPOINT = "class Painel::Home::Index < Boto::Endpoint\n  get \"/\"\nend\n"

  def test_a_view_whose_endpoint_has_no_route_is_pointed_out_with_both_files
    warnings = warnings_for("views/home/index.rb" => VIEW, "endpoints/home/index.rb" => ENDPOINT)

    assert_equal 1, warnings.size
    assert_includes warnings.first, "painel: endpoints/home/index.rb has no route, but views/home/index.rb renders it"
  end

  def test_a_view_whose_endpoint_has_a_get_route_is_not_pointed_out
    assert_empty warnings_for("views/home/index.rb" => VIEW, "endpoints/home/index.rb" => ROUTED_ENDPOINT)
  end

  def test_an_endpoint_with_another_verb_has_a_route_too
    files = { "views/orders/create.rb" => VIEW.sub("Home::Index", "Orders::Create"),
              "endpoints/orders/create.rb" => "class X < Boto::Endpoint\n  post \"/orders\"\nend\n" }

    assert_empty warnings_for(files)
  end

  def test_a_view_without_a_mirrored_endpoint_is_pointed_out
    warnings = warnings_for("views/home/index.rb" => VIEW)

    assert_equal 1, warnings.size
    assert_includes warnings.first, "painel: views/home/index.rb has no endpoint beside it"
  end

  def test_a_component_needs_no_route
    assert_empty warnings_for("components/cart.rb" => "class Painel::Components::Cart < Boto::Component\nend\n")
  end

  private

  def warnings_for(files)
    with_web_project(files) do |layout, dir|
      source = Boto::CLI::Warnings::ViewSource.new(layout, dir: dir)
      Boto::CLI::Warnings::ViewRoute.new(project: PROJECT, source: source).warnings
    end
  end
end
