# frozen_string_literal: true

require "test_helper"
require "support/web_warnings_helpers"

class Boto::CLI::Warnings::WebProjectTest < Minitest::Test
  include WebWarningsHelpers

  PAGE_WITHOUT_ROUTE = "class Painel::Views::Home::Index < Boto::View\nend\n"

  def test_the_views_folder_warnings_run_without_the_loaded_code
    warnings = warnings_for("views/home/index.rb" => PAGE_WITHOUT_ROUTE)

    assert_equal 1, warnings.size
    assert_includes warnings.first, "views/home/index.rb defines a view without a route"
  end

  def test_a_project_with_a_clean_views_folder_has_no_warning
    assert_empty warnings_for("views/home/index.rb" => "class Painel::Views::Home::Index < Boto::View\n  get \"/\"\nend\n")
  end

  private

  def warnings_for(files)
    with_web_project(files) do |_layout, dir|
      project = Boto::Project.new(name: PROJECT, template: :web, refs: [], line: 1, paths: {})
      Boto::CLI::Warnings::WebProject.new(project: project, dir: dir, configuration: nil).warnings
    end
  end
end
