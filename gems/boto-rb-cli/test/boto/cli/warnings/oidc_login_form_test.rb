# frozen_string_literal: true

require "test_helper"
require "support/web_warnings_helpers"

class Boto::CLI::Warnings::OidcLoginFormTest < Minitest::Test
  include WebWarningsHelpers

  OIDC_CONFIGURATION = Configuration.new([:oidc])
  HOME = "views/home/index.html.erb"
  LOGIN_FORM = "<form method=\"get\" action=\"/login/google\"><button>Entrar</button></form>\n"
  LOGIN_LINK = "<a href=\"/login/google\">Entrar</a>\n"

  def test_a_form_to_the_login_route_is_pointed_out_with_its_line
    warnings = warnings_for(OIDC_CONFIGURATION, HOME => "<p>x</p>\n#{LOGIN_FORM}")

    assert_equal 1, warnings.size
    assert_includes warnings.first, "painel: views/home/index.html.erb:2 starts the login with a <form>"
  end

  def test_a_form_to_the_login_route_after_the_script_name_is_checked_too
    template = "<form action=\"<%= request.script_name %>/login/google\"></form>\n"

    assert_equal 1, warnings_for(OIDC_CONFIGURATION, HOME => template).size
  end

  def test_a_link_to_the_login_route_does_not_warn
    assert_empty warnings_for(OIDC_CONFIGURATION, HOME => LOGIN_LINK)
  end

  def test_a_form_to_another_route_does_not_warn
    assert_empty warnings_for(OIDC_CONFIGURATION, HOME => "<form action=\"/logout\"></form>\n")
  end

  def test_a_project_without_oidc_does_not_warn
    assert_empty warnings_for(Configuration.new([]), HOME => LOGIN_FORM)
  end

  def test_a_project_whose_configuration_could_not_be_read_does_not_warn
    assert_empty warnings_for(nil, HOME => LOGIN_FORM)
  end

  private

  def warnings_for(configuration, files)
    with_web_project(files) do |layout, dir|
      source = Boto::CLI::Warnings::ViewSource.new(layout, dir: dir)
      Boto::CLI::Warnings::OidcLoginForm.new(project: PROJECT, source: source, configuration: configuration).warnings
    end
  end
end
