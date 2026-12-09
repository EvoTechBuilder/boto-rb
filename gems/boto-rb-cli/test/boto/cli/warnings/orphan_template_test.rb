# frozen_string_literal: true

require "test_helper"
require "support/web_warnings_helpers"

class Boto::CLI::Warnings::OrphanTemplateTest < Minitest::Test
  include WebWarningsHelpers

  TEMPLATE = "<p>Shown</p>\n"

  def test_a_template_no_view_renders_is_pointed_out_with_its_file
    files = {
      "views/home/index.rb" => view("Home"),
      "views/home/index.html.erb" => TEMPLATE,
      "views/old.html.erb" => TEMPLATE
    }
    warnings = warnings_for(files)

    assert_equal 1, warnings.size
    assert_includes warnings.first, "painel: views/old.html.erb is a template that no page renders"
  end

  def test_a_template_beside_its_view_class_is_not_pointed_out
    files = { "views/routed.rb" => view("Routed"), "views/routed.html.erb" => TEMPLATE }

    assert_empty warnings_for(files)
  end

  def test_the_template_of_a_view_without_an_endpoint_is_not_pointed_out
    files = { "views/draft.rb" => view("Draft"), "views/draft.html.erb" => TEMPLATE }

    assert_empty warnings_for(files)
  end

  def test_a_component_template_in_the_private_folder_is_not_pointed_out
    files = { "components/cart.rb" => "class Cart < Boto::Component\nend\n",
              "views/_components/cart.html.erb" => TEMPLATE }

    assert_empty warnings_for(files)
  end

  def test_the_private_folders_of_views_are_not_pointed_out
    files = { "views/_layouts/application.html.erb" => TEMPLATE, "views/_components/cart.html.erb" => TEMPLATE }

    assert_empty warnings_for(files)
  end

  private

  def view(name) = "class WebWarningsOrphan#{name} < Boto::View\nend\n"

  # Read from the files: no view class is loaded.
  def warnings_for(files)
    with_web_project(files) do |layout, dir|
      source = Boto::CLI::Warnings::ViewSource.new(layout, dir: dir)
      Boto::CLI::Warnings::OrphanTemplate.new(project: PROJECT, source: source, layout: layout).warnings
    end
  end
end
