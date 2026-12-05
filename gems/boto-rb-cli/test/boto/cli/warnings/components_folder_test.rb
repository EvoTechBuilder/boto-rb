# frozen_string_literal: true

require "test_helper"
require "support/web_warnings_helpers"

class Boto::CLI::Warnings::ComponentsFolderTest < Minitest::Test
  include WebWarningsHelpers

  def test_a_components_folder_under_src_is_pointed_out
    warnings = warnings_for("src/components/cart.rb" => "class Cart; end\n", "src/views/home/index.rb" => "")

    assert_equal 1, warnings.size
    assert_includes warnings.first, "painel: src/components holds components at the top of the code"
    assert_includes warnings.first, "views/_components/"
  end

  def test_a_components_folder_in_a_flat_project_is_pointed_out_without_src
    warnings = warnings_for("components/cart.rb" => "class Cart; end\n")

    assert_equal 1, warnings.size
    assert_includes warnings.first, "painel: components holds components"
  end

  def test_the_private_components_folder_under_views_is_not_pointed_out
    assert_empty warnings_for("src/views/_components/cart.rb" => "class Cart; end\n")
  end

  def test_a_project_without_a_components_folder_has_no_warning
    assert_empty warnings_for("src/views/home/index.rb" => "")
  end

  private

  def warnings_for(files)
    with_web_project(files) do |layout, _dir|
      Boto::CLI::Warnings::ComponentsFolder.new(project: PROJECT, layout: layout).warnings
    end
  end
end
