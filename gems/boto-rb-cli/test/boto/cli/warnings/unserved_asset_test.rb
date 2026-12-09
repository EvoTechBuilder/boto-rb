# frozen_string_literal: true

require "test_helper"
require "support/web_warnings_helpers"

class Boto::CLI::Warnings::UnservedAssetTest < Minitest::Test
  include WebWarningsHelpers

  SERVED_LIST = "svg, png, jpg, jpeg, gif, webp, avif, ico and woff2"

  def test_a_file_the_web_project_does_not_serve_is_pointed_out_with_its_file
    warnings = warnings_for("src/assets/notes.txt" => "notes\n")

    assert_equal ["painel: src/assets/notes.txt is not served (web projects serve lowercase names ending in " \
                  "#{SERVED_LIST} from src/assets)"],
                 warnings
  end

  def test_a_served_extension_is_not_pointed_out
    warnings = warnings_for("src/assets/boto-logo.svg" => "<svg/>\n", "src/assets/photo.png" => "png\n")

    assert_empty warnings
  end

  def test_the_stylesheet_is_not_pointed_out
    assert_empty warnings_for("src/assets/application.css" => "body {}\n")
  end

  def test_the_files_in_the_hooks_subfolder_are_not_pointed_out
    warnings = warnings_for("src/assets/hooks/app.js" => "x\n", "src/assets/hooks/notes.txt" => "x\n")

    assert_empty warnings
  end

  def test_hidden_files_are_not_pointed_out
    assert_empty warnings_for("src/assets/.DS_Store" => "x\n")
  end

  def test_a_name_the_server_refuses_is_pointed_out
    warnings = warnings_for("src/assets/Logo.svg" => "<svg/>\n", "src/assets/logo.dark.svg" => "<svg/>\n")

    assert_equal 2, warnings.size
  end

  def test_a_flat_project_is_checked_at_its_own_assets_folder
    warnings = warnings_for("assets/notes.txt" => "notes\n")

    assert_equal 1, warnings.size
    assert_includes warnings.first, "painel: assets/notes.txt is not served"
  end

  private

  def warnings_for(files)
    with_web_project(files) do |layout, dir|
      Boto::CLI::Warnings::UnservedAsset.new(project: PROJECT, dir: dir, layout: layout).warnings
    end
  end
end
