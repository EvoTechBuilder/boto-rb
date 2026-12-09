# frozen_string_literal: true

require "test_helper"
require "support/cookie_warnings_helpers"

class Boto::CLI::Warnings::UndeclaredCookieTest < Minitest::Test
  include CookieWarningsHelpers

  def test_read_of_an_undeclared_cookie_is_pointed_out_with_its_file_and_line
    warnings = warnings_for("login.rb" => endpoint("get \"/me\"", "def call(**) = get_cookie(:session)"))

    assert_equal ["orders: endpoints/login.rb:3 uses the cookie :session, which the endpoint does not declare " \
                  "(add `cookie :session` to the class)"], warnings
  end

  def test_write_and_delete_of_an_undeclared_cookie_ask_for_sets_cookie
    body = "def call(**)\n    set_cookie(:token, 1)\n    delete_cookie(:old)\n  end"
    warnings = warnings_for("login.rb" => endpoint("post \"/login\"", body))

    assert_equal 2, warnings.size
    assert_includes warnings.first, "endpoints/login.rb:4 uses the cookie :token"
    assert_includes warnings.last, "endpoints/login.rb:5 uses the cookie :old"
    assert_includes warnings.last, "(add `sets_cookie :old` to the class)"
  end

  def test_declared_cookies_are_not_pointed_out
    declarations = "cookie :session\n  sets_cookie :token"
    body = "def call(**) = [get_cookie(:session), set_cookie(:token, 1)]"

    assert_empty warnings_for("login.rb" => endpoint("post \"/login\"", "#{declarations}\n  #{body}"))
  end

  def test_string_names_match_symbol_declarations
    source = endpoint("get \"/me\"", "cookie \"session\"\n  def call(**) = get_cookie(\"session\")")

    assert_empty warnings_for("me.rb" => source)
  end

  def test_a_cookie_declared_in_another_class_is_not_enough
    files = { "me.rb" => endpoint("get \"/me\"", "cookie :session"),
              "logout.rb" => endpoint("get \"/logout\"", "def call(**) = get_cookie(:session)") }
    warnings = warnings_for(files)

    assert_equal 1, warnings.size
    assert_includes warnings.first, "endpoints/logout.rb:3"
  end

  def test_dynamic_names_are_not_pointed_out
    source = endpoint("get \"/me\"", "def call(name:) = get_cookie(name)")

    assert_empty warnings_for("me.rb" => source)
  end

  def test_a_class_that_is_not_an_endpoint_is_ignored
    source = "class Helper\n  def call(**) = get_cookie(:session)\nend\n"

    assert_empty warnings_for("helper.rb" => source)
  end

  private

  def endpoint(declaration, body)
    "class Orders::Login < Boto::Endpoint\n  #{declaration}\n  #{body}\nend\n"
  end

  def warnings_for(files)
    Boto::CLI::Warnings::UndeclaredCookie.new(project: PROJECT, endpoints: cookie_endpoints(files)).warnings
  end
end
