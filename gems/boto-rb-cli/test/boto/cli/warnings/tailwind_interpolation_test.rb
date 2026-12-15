# frozen_string_literal: true

require "test_helper"
require "support/web_warnings_helpers"

class Boto::CLI::Warnings::TailwindInterpolationTest < Minitest::Test
  include WebWarningsHelpers

  TAILWIND_GEMFILE = "gem \"tailwindcss-ruby\"\n"
  INTERPOLATED = "<p class=\"bg-<%= color %>-500\">x</p>\n<p class=\"bg-red-500\">y</p>\n"

  def test_a_class_built_with_an_erb_output_is_pointed_out_with_its_line
    warnings = warnings_for("Gemfile" => TAILWIND_GEMFILE, "views/home/index.html.erb" => INTERPOLATED)

    assert_equal 1, warnings.size
    assert_includes warnings.first, "painel: views/home/index.html.erb:1 builds a class with an ERB output"
  end

  def test_single_quoted_class_is_checked_too
    warnings = warnings_for("Gemfile" => TAILWIND_GEMFILE,
                            "views/home/index.html.erb" => "<p class='p-<%= n %>'>x</p>\n")

    assert_equal 1, warnings.size
  end

  def test_a_project_without_tailwind_has_no_warning
    assert_empty warnings_for("Gemfile" => "gem \"phlex\"\n", "views/home/index.html.erb" => INTERPOLATED)
  end

  def test_a_project_without_a_gemfile_has_no_warning
    assert_empty warnings_for("views/home/index.html.erb" => INTERPOLATED)
  end

  private

  def warnings_for(files)
    with_web_project(files) do |layout, dir|
      source = Boto::CLI::Warnings::ViewSource.new(layout, dir: dir)
      Boto::CLI::Warnings::TailwindInterpolation.new(project: PROJECT, source: source,
                                                     gemfile: File.join(dir, "Gemfile")).warnings
    end
  end
end
