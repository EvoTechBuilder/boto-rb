# frozen_string_literal: true

require "test_helper"

# The layouts through the whole app: the header of the signed-in pages, the bare layout of the login,
# and the theme cookie.
class KitchenLayoutsTest < Minitest::Test
  def test_the_header_of_a_signed_in_page_has_the_user_the_logout_form_and_the_theme
    cookie, _csrf = session_for(new_user)

    html = http(:get, "/orders/new", cookie:, accept: "text/html").body

    assert_includes html, 'data-test="current-user"'
    assert_includes html, 'action="/logout"'
    assert_includes html, 'data-test="theme-toggle"'
  end

  def test_the_login_page_has_no_user_and_no_theme
    html = http(:get, "/login", accept: "text/html").body

    refute_includes html, 'data-test="current-user"'
    refute_includes html, 'data-test="theme-toggle"'
  end

  def test_the_html_takes_the_theme_of_the_cookie
    dark = http(:get, "/login", accept: "text/html", cookie: "kitchen_theme=dark").body
    light = http(:get, "/login", accept: "text/html").body

    assert_includes dark, '<html data-theme="dark">'
    assert_includes light, '<html data-theme="light">'
  end

  def test_the_theme_component_starts_from_the_cookie
    cookie, _csrf = session_for(new_user)

    html = http(:get, "/orders/new", cookie: "#{cookie}; kitchen_theme=dark", accept: "text/html").body

    assert_includes html, "Tema claro"
  end
end
