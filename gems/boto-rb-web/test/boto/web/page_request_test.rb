# frozen_string_literal: true

require "test_helper"
require "support/web_app_helpers"
require "support/app/endpoints/currency"
require "support/app/views/currency"
require "support/app/endpoints/counter"
require "support/app/views/counter"
require "support/app_layout"

# A view's endpoint reads the request and writes cookies through the whole stack: the GET renders the view, the action
# answers the header. A view has no request, so it reaches the cookies through its invoker only.
class Boto::Web::PageRequestTest < Minitest::Test
  include WebAppHelpers

  def test_the_page_renders_the_cookie_of_the_request
    html = page(build_app, "/currency", bearer.merge("HTTP_COOKIE" => "currency=USD")).body

    assert_includes html, "<p>Currency: USD</p>"
  end

  def test_the_page_without_the_cookie_renders_the_default
    assert_includes page(build_app, "/currency", bearer).body, "<p>Currency: BRL</p>"
  end

  def test_the_get_answers_the_cookie_that_the_endpoint_sets
    response = page(build_app, "/currency", bearer)

    assert_includes response.headers["set-cookie"], "currency=BRL"
  end

  def test_a_page_that_sets_no_cookie_answers_no_set_cookie
    refute page(build_app, "/counter", bearer).headers.key?("set-cookie")
  end

  def test_the_action_answers_the_cookie_it_sets
    response = post_envelope(build_app, action_envelope(currency_token, "choose", "choice" => "EUR"), bearer)

    assert_equal 200, response.status
    assert_includes response.headers["set-cookie"], "currency=EUR"
  end

  private

  def currency_token = app_snapshot.dump(build_view(WebAppProject::Views::Currency, { code: "BRL" }))
end
