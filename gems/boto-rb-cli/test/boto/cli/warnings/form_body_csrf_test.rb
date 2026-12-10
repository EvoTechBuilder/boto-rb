# frozen_string_literal: true

require "test_helper"
require "support/cookie_warnings_helpers"

module FormBodyCsrfShop
  class Form < Boto::Schema
    field :name, String
  end

  class Create < Boto::Endpoint
    post "/forms"
    body Form, form: true

    def call(**) = {}
  end

  class Skipped < Boto::Endpoint
    post "/forms/skipped"
    body Form, form: true
    skip :csrf

    def call(**) = {}
  end

  class Json < Boto::Endpoint
    post "/forms/json"
    body Form

    def call(**) = {}
  end
end

class Boto::CLI::Warnings::FormBodyCsrfTest < Minitest::Test
  include CookieWarningsHelpers

  NO_PLUGINS = CookieWarningsHelpers::Declared.new(names: []).freeze
  SESSIONS_PLUGIN = CookieWarningsHelpers::Declared.new(names: [:sessions]).freeze
  SESSIONS_AND_CSRF = CookieWarningsHelpers::Declared.new(names: %i[sessions csrf]).freeze
  CSRF_PLUGIN = CookieWarningsHelpers::Declared.new(names: [:csrf]).freeze

  def test_form_body_with_sessions_and_no_csrf_is_pointed_out
    assert_equal [message_for("FormBodyCsrfShop::Create")], warnings_for([FormBodyCsrfShop::Create], SESSIONS_PLUGIN)
  end

  def test_form_body_with_sessions_and_csrf_is_not_pointed_out
    assert_empty warnings_for([FormBodyCsrfShop::Create], SESSIONS_AND_CSRF)
  end

  def test_form_body_that_skips_csrf_is_pointed_out
    assert_equal [message_for("FormBodyCsrfShop::Skipped")], warnings_for([FormBodyCsrfShop::Skipped], CSRF_PLUGIN)
  end

  def test_endpoint_without_form_body_is_not_pointed_out
    assert_empty warnings_for([FormBodyCsrfShop::Json], SESSIONS_PLUGIN)
  end

  def test_without_sessions_or_csrf_there_is_nothing_to_say
    assert_empty warnings_for([FormBodyCsrfShop::Create], NO_PLUGINS)
  end

  def test_without_a_configuration_there_is_nothing_to_say
    assert_empty warnings_for([FormBodyCsrfShop::Create], nil)
  end

  private

  def message_for(endpoint)
    format(Boto::CLI::Warnings::FormBodyCsrf::MESSAGE, project: PROJECT, endpoint:)
  end

  def warnings_for(endpoints, configuration)
    Boto::CLI::Warnings::FormBodyCsrf.new(project: PROJECT, endpoints:, configuration:).warnings
  end
end
