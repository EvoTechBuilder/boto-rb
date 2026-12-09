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
require "support/shop/src/schemas/me_schema"
require "support/shop/src/schemas/stock_schema"
require "support/shop/src/endpoints/me/show"
require "support/shop/src/endpoints/products/stock"
require "support/shop/src/components/current_user"
require "support/shop/src/components/stock_badge"
require "support/shop/src/endpoints/vault"
require "support/shop/src/views/vault"

# A component's source runs the endpoint in the page's request: its return mounts the component, and a refused one
# answers the error page of the whole request.
class Boto::Web::SourceRequestTest < Minitest::Test
  include WebAppHelpers

  BROWSER = { "HTTP_ACCEPT" => "text/html" }.freeze

  def test_a_page_mounts_each_component_with_the_return_of_its_source
    body = get(shop_app, "/products/1", BROWSER).body

    assert_includes body, %(data-component="ShopProject::Components::CurrentUser")
    assert_includes body, %(<span class="me">Ana</span>)
    assert_includes body, %(data-component="ShopProject::Components::StockBadge")
    assert_includes body, "<em>stock 10</em>"
  end

  def test_a_source_refused_by_its_endpoint_answers_the_error_page_of_the_request
    response = get(shop_app, "/vault", BROWSER)

    assert_equal 403, response.status
    assert_includes response.body, "<h1>403 Forbidden</h1>"
    refute_includes response.body, "closed"
  end

  private

  def shop_app
    Boto::App.new(namespace: ShopProject, plugins: [], env_name: "test", env: ENV_HASH, error_output: StringIO.new,
                  extensions: [Boto::Web::AppExtension.new], extension_options: { web: {} },
                  project_layout: ShopLayout::LAYOUT)
  end
end
