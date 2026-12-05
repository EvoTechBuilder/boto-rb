# frozen_string_literal: true

require "test_helper"
require "support/web_warnings_helpers"

class Boto::CLI::Warnings::ServerReadsTest < Minitest::Test
  include WebWarningsHelpers

  SERVER_TEMPLATE = "<p>Total: <%= WebWarningsShipping.quote(items) %></p>\n<p>Shown</p>\n"
  BROWSER_TEMPLATE = "<p>Shown</p>\n"

  def test_a_read_outside_the_browser_subset_is_pointed_out_with_its_file_and_line
    warnings = warnings_for("WebWarningsServerCart", "server_cart", SERVER_TEMPLATE)

    assert_equal 1, warnings.size
    assert_includes warnings.first, "painel: views/_components/server_cart.html.erb:1 " \
                                    "reads WebWarningsShipping.quote(items) on the server"
  end

  def test_a_template_made_of_browser_reads_is_not_pointed_out
    assert_empty warnings_for("WebWarningsBrowserCart", "browser_cart", BROWSER_TEMPLATE)
  end

  def test_a_template_that_does_not_compile_is_pointed_out_as_not_checked
    warnings = warnings_for("WebWarningsBrokenCart", "broken_cart", "<% while %>\n")

    assert_equal 1, warnings.size
    assert_includes warnings.first, "views/_components/broken_cart.html.erb could not be checked"
  end

  private

  # The component is written under components/ and its template under views/_components/, as the layout mirrors them.
  # Loads the component from the project folder, so its class has the source location its template is found by.
  def warnings_for(class_name, name, template)
    source = "class #{class_name} < Boto::Component\n  selector \"boto-#{class_name.downcase}\"\nend\n"
    files = { "components/#{name}.rb" => source, "views/_components/#{name}.html.erb" => template }
    with_web_project(files) do |layout, dir|
      load File.join(dir, "components/#{name}.rb")
      locator = Boto::Web::TemplateLocator.new(layout)
      registry = Boto::Web::Registry.new(components: [Object.const_get(class_name)], locator: locator)
      Boto::CLI::Warnings::ServerReads.new(project: PROJECT, dir: dir, registry: registry, helper_names: []).warnings
    end
  end
end
