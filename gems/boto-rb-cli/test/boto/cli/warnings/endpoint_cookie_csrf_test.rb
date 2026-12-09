# frozen_string_literal: true

require "test_helper"
require "support/cookie_warnings_helpers"

class Boto::CLI::Warnings::EndpointCookieCsrfTest < Minitest::Test
  include CookieWarningsHelpers

  NO_PLUGINS = Declared.new(names: []).freeze
  CSRF_PLUGIN = Declared.new(names: [:csrf]).freeze

  def test_post_that_reads_a_cookie_without_csrf_or_strict_is_pointed_out
    warnings = warnings_for("logout.rb" => endpoint("post \"/logout\"", "cookie :session"))

    assert_equal ["orders: endpoints/logout.rb:2 changes state with POST and reads the cookie :session, which a " \
                  "form on another site can send (add plugin.use :csrf, or sets_cookie with same_site: :strict)"],
                 warnings
  end

  def test_every_unsafe_verb_is_checked
    %w[put patch delete].each do |verb|
      warnings = warnings_for("x.rb" => endpoint("#{verb} \"/x\"", "cookie :session"))

      assert_includes warnings.first, "changes state with #{verb.upcase}", verb
    end
  end

  def test_get_that_reads_a_cookie_is_not_pointed_out
    assert_empty warnings_for("me.rb" => endpoint("get \"/me\"", "cookie :session"))
  end

  def test_query_that_reads_a_cookie_is_not_pointed_out
    assert_empty warnings_for("search.rb" => endpoint("query \"/search\"", "cookie :session"))
  end

  def test_csrf_plugin_silences_the_warning
    files = { "logout.rb" => endpoint("post \"/logout\"", "cookie :session") }

    assert_empty warnings_for(files, CSRF_PLUGIN)
  end

  def test_strict_same_site_on_the_cookie_silences_the_warning
    files = { "login.rb" => endpoint("post \"/login\"", "sets_cookie :session, same_site: :strict"),
              "logout.rb" => endpoint("post \"/logout\"", "cookie :session") }

    assert_empty warnings_for(files)
  end

  def test_strict_on_a_cookie_of_another_name_does_not_silence_it
    files = { "login.rb" => endpoint("post \"/login\"", "sets_cookie :other, same_site: :strict"),
              "logout.rb" => endpoint("post \"/logout\"", "cookie :session") }

    assert_equal 1, warnings_for(files).size
  end

  def test_lax_same_site_does_not_silence_the_warning
    files = { "login.rb" => endpoint("post \"/login\"", "sets_cookie :session, same_site: :lax"),
              "logout.rb" => endpoint("post \"/logout\"", "cookie :session") }

    assert_equal 1, warnings_for(files).size
  end

  def test_dynamic_cookie_names_are_not_pointed_out
    assert_empty warnings_for("x.rb" => endpoint("post \"/x\"", "cookie name"))
  end

  def test_without_a_configuration_there_is_nothing_to_say
    assert_empty warnings_for({ "x.rb" => endpoint("post \"/x\"", "cookie :session") }, nil)
  end

  private

  def endpoint(declaration, body)
    "class Orders::Logout < Boto::Endpoint\n  #{declaration}\n  #{body}\n  def call(**) = {}\nend\n"
  end

  def warnings_for(files, configuration = NO_PLUGINS)
    endpoints = cookie_endpoints(files)
    Boto::CLI::Warnings::EndpointCookieCsrf.new(project: PROJECT, endpoints: endpoints,
                                                configuration: configuration).warnings
  end
end
