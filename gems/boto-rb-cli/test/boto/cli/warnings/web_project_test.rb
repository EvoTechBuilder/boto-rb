# frozen_string_literal: true

require "test_helper"
require "support/web_warnings_helpers"

class Boto::CLI::Warnings::WebProjectTest < Minitest::Test
  include WebWarningsHelpers

  VIEW = "class Painel::Views::Home::Index < Boto::View\nend\n"
  ENDPOINT = "class Painel::Home::Index < Boto::Endpoint\nend\n"

  def test_the_view_warnings_run_without_the_loaded_code
    warnings = warnings_for("views/home/index.rb" => VIEW, "endpoints/home/index.rb" => ENDPOINT)

    assert_equal 1, warnings.size
    assert_includes warnings.first, "endpoints/home/index.rb has no route, but views/home/index.rb renders it"
  end

  def test_a_project_with_a_clean_view_has_no_warning
    files = { "views/home/index.rb" => VIEW,
              "endpoints/home/index.rb" => "class Painel::Home::Index < Boto::Endpoint\n  get \"/\"\nend\n" }

    assert_empty warnings_for(files)
  end

  private

  def warnings_for(files)
    with_web_project(files) do |_layout, dir|
      project = Boto::Project.new(name: PROJECT, template: :web, refs: [], line: 1, paths: {})
      Boto::CLI::Warnings::WebProject.new(project: project, dir: dir, configuration: nil).warnings
    end
  end
end
