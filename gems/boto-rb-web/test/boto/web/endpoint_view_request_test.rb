# frozen_string_literal: true

require "test_helper"
require "stringio"
require "support/web_app_helpers"
require "support/shop_layout"
require "support/shop/src/schemas/product_schema"
require "support/shop/src/endpoints/products/index"
require "support/shop/src/endpoints/products/show"
require "support/shop/src/views/products/index"
require "support/shop/src/views/products/show"

# An endpoint with a view answers HTML to a browser and its JSON to any other client, through a whole Boto::App.
class Boto::Web::EndpointViewRequestTest < Minitest::Test
  include WebAppHelpers

  BROWSER = { "HTTP_ACCEPT" => "text/html" }.freeze
  HTML_TYPE = "text/html; charset=utf-8"

  def test_a_browser_gets_the_view_rendered_with_the_endpoint_return
    response = get(shop_app, "/products", BROWSER)

    assert_equal 200, response.status
    assert_equal HTML_TYPE, response.headers["content-type"]
    assert_includes response.body, "<li>Caneca</li>"
    assert_includes response.body, "<li>Camiseta</li>"
    assert_includes response.body, %(data-component="ShopProject::Views::Products::Index")
    assert_includes response.body, "data-snapshot="
    assert_includes response.body, "<title>ShopProject</title>"
  end

  def test_a_client_that_does_not_ask_for_html_gets_the_json_of_the_endpoint
    body = JSON.parse(get(shop_app, "/products").body)

    assert_equal [{ "id" => 1, "name" => "Caneca" }, { "id" => 2, "name" => "Camiseta" }], body
  end

  def test_a_failed_endpoint_answers_the_error_page_with_its_status
    response = get(shop_app, "/products/9", BROWSER)

    assert_equal 404, response.status
    assert_equal HTML_TYPE, response.headers["content-type"]
    assert_includes response.body, "<h1>404 Not Found</h1>"
    refute_includes response.body, "does not exist"
  end

  def test_a_view_of_one_product_renders_its_mount
    assert_includes get(shop_app, "/products/1", BROWSER).body, "<h1>Caneca</h1>"
  end

  # Actions of an endpoint view come in task 5: until then the browser gets the protocol's error, not a 500.
  def test_an_action_sent_for_an_endpoint_view_is_a_protocol_error
    token = get(shop_app, "/products", BROWSER).body[/data-snapshot="([^"]+)"/, 1]
    envelope = action_envelope(token, "buy", "id" => 1)

    response = post_envelope(shop_app, envelope, "CONTENT_TYPE" => "application/json")

    assert_equal 400, response.status
    assert_equal "invalid_snapshot", JSON.parse(response.body)["reason"]
  end

  private

  def shop_app
    Boto::App.new(namespace: ShopProject, plugins: [], env_name: "test", env: ENV_HASH, error_output: StringIO.new,
                  extensions: [Boto::Web::AppExtension.new], extension_options: { web: {} },
                  project_layout: ShopLayout::LAYOUT)
  end
end
