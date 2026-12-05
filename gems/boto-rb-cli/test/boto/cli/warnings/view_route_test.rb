# frozen_string_literal: true

require "test_helper"
require "support/web_warnings_helpers"

class Boto::CLI::Warnings::ViewRouteTest < Minitest::Test
  include WebWarningsHelpers

  PAGE = "class Painel::Views::Home::Index < Boto::View\nend\n"
  ROUTED_PAGE = "class Painel::Views::Home::Index < Boto::View\n  get \"/\"\nend\n"

  def test_a_page_without_a_route_is_pointed_out_with_its_file
    warnings = warnings_for("views/home/index.rb" => PAGE)

    assert_equal 1, warnings.size
    assert_includes warnings.first, "painel: views/home/index.rb defines a view without a route"
  end

  def test_a_page_with_a_get_route_is_not_pointed_out
    assert_empty warnings_for("views/home/index.rb" => ROUTED_PAGE)
  end

  def test_a_page_with_another_verb_has_a_route_too
    assert_empty warnings_for("views/orders/create.rb" => "class X < Boto::View\n  post \"/orders\"\nend\n")
  end

  def test_a_file_in_a_private_folder_needs_no_route
    assert_empty warnings_for("views/_components/cart.rb" => PAGE)
  end

  def test_a_project_without_a_views_folder_has_no_warning
    assert_empty warnings_for("endpoints/users.rb" => PAGE)
  end

  private

  def warnings_for(files)
    with_web_project(files) do |layout, _dir|
      source = Boto::CLI::Warnings::ViewSource.new(layout)
      Boto::CLI::Warnings::ViewRoute.new(project: PROJECT, source: source).warnings
    end
  end
end
