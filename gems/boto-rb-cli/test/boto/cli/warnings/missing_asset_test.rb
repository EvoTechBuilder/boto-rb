# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::Warnings::MissingAssetTest < Minitest::Test
  SOURCE = <<~BOTO
    solution "shop"
    project "painel", template: :web
    project "sales", template: :webapi
  BOTO

  LAYOUT = "apps/painel/src/views/_layouts/application.html.erb"
  LOGO = "apps/painel/src/assets/logo.svg"
  MISSING_ON_LINE_SEVEN = "#{"\n" * 6}<img src=\"<%= asset_path(\"nao.svg\") %>\">\n"
  USES_LOGO = "<img src=\"<%= asset_path(\"logo.svg\") %>\">\n"

  def test_a_layout_asking_a_missing_asset_is_pointed_out_with_its_file_and_line
    warnings = warnings_for(LAYOUT => MISSING_ON_LINE_SEVEN)

    assert_equal 1, warnings.size
    assert_equal "painel: src/views/_layouts/application.html.erb:7 asks asset_path(\"nao.svg\"), " \
                 "but src/assets/nao.svg is not served (missing, or a name the server refuses)", warnings.first
  end

  def test_an_existing_asset_passes
    warnings = warnings_for(LAYOUT => USES_LOGO, LOGO => "<svg/>\n")

    assert_empty warnings
  end

  def test_a_name_the_server_refuses_fails_even_when_the_file_exists
    warnings = warnings_for(LAYOUT => "<%= asset_path(\"Logo.svg\") %>\n",
                            "apps/painel/src/assets/Logo.svg" => "<svg/>\n")

    assert_equal 1, warnings.size
  end

  def test_a_single_quoted_name_is_checked_too
    warnings = warnings_for(LAYOUT => "<%= asset_path('nao.svg') %>\n")

    assert_equal 1, warnings.size
    assert_includes warnings.first, "asks asset_path(\"nao.svg\")"
  end

  def test_an_asset_only_in_a_subfolder_does_not_count_as_served
    warnings = warnings_for(LAYOUT => USES_LOGO, "apps/painel/src/assets/hooks/logo.svg" => "<svg/>\n")

    assert_equal 1, warnings.size
    assert_includes warnings.first, "but src/assets/logo.svg is not served"
  end

  def test_a_project_that_is_not_web_is_not_looked_at
    warnings = warnings_for("apps/sales/src/views/_layouts/application.html.erb" => MISSING_ON_LINE_SEVEN)

    assert_empty warnings
  end

  private

  def warnings_for(files)
    Dir.mktmpdir do |root|
      files.each { |relative, body| write(root, relative, body) }
      plan = Boto::Botofile.parse(SOURCE)
      Boto::CLI::Warnings::MissingAsset.for_projects(plan.projects, root: root)
    end
  end

  def write(root, relative, body)
    path = File.join(root, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
  end
end
