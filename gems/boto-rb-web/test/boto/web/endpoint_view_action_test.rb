# frozen_string_literal: true

require "test_helper"
require "stringio"
require "support/web_app_helpers"
require "support/shop_layout"
require "support/shop/src/schemas/product_schema"
require "support/shop/src/endpoints/products/index"
require "support/shop/src/endpoints/products/show"
require "support/shop/src/endpoints/cart/add"
require "support/shop/src/endpoints/checkout/start"
require "support/shop/src/views/products/index"
require "support/shop/src/views/products/show"
require "support/shop/src/schemas/me_schema"
require "support/shop/src/schemas/stock_schema"
require "support/shop/src/endpoints/me/show"
require "support/shop/src/endpoints/products/stock"
require "support/shop/src/components/current_user"
require "support/shop/src/components/stock_badge"

# The actions and the refresh of an endpoint view: they run through the endpoint it mirrors, and the snapshot signs the
# params of that endpoint.
class Boto::Web::EndpointViewActionTest < Minitest::Test
  include WebAppHelpers

  BROWSER = { "HTTP_ACCEPT" => "text/html" }.freeze
  SNAPSHOT_PATTERN = /data-snapshot="([^"]+)"/

  def test_an_action_calls_the_endpoint_and_states_its_return
    response = post_envelope(shop_app, action_envelope(index_token, "buy", "id" => 1))

    assert_equal 200, response.status
    assert_equal({ "id" => 1, "name" => "Caneca" }, states(response)["added"])
  end

  def test_a_422_of_the_endpoint_reaches_the_view_as_its_messages
    response = post_envelope(shop_app, action_envelope(index_token, "buy", "id" => 2))

    assert_equal 200, response.status
    assert_equal ["is out of stock"], states(response)["messages"]
  end

  def test_the_action_runs_through_the_middleware_of_the_mirrored_endpoint
    response = post_envelope(shop_app, action_envelope(index_token, "buy", "id" => 1), "HTTP_X_DENY" => "1")

    assert_equal 403, response.status
  end

  def test_an_action_of_an_endpoint_view_is_named_by_its_label
    app = shop_app
    seen = []
    wrapper = ->(env) { app.call(env).tap { seen << env[Boto::App::ROUTE_KEY] } }

    post_envelope(wrapper, action_envelope(index_token, "buy", "id" => 1))

    assert_equal ["/_boto/web/views/products/index#buy"], seen
  end

  def test_refresh_runs_the_endpoint_again_with_the_params_of_the_snapshot
    response = post_envelope(shop_app, refresh_envelope(show_token(1)))

    assert_equal 200, response.status
    assert_equal({ "id" => 1, "name" => "Caneca" }, states(response)["product"])
  end

  def test_refresh_with_the_params_of_a_missing_product_answers_the_endpoint_status
    response = post_envelope(shop_app, refresh_envelope(show_token(9)))

    assert_equal 404, response.status
    assert_equal "error", JSON.parse(response.body)["reason"]
  end

  def test_the_page_snapshot_carries_the_params_of_the_endpoint
    view = app_snapshot.load(show_token(1))

    assert_equal 1, view.id
  end

  def test_a_tampered_snapshot_of_a_view_is_refused
    response = post_envelope(shop_app, refresh_envelope(tampered(show_token(1))))

    assert_equal 400, response.status
    assert_equal "invalid_snapshot", JSON.parse(response.body)["reason"]
  end

  def test_an_action_answers_the_commands_it_queued_for_the_browser
    envelope = action_envelope(index_token, "visit", "path" => "/products/1")
    envelope["browser"] = { "location" => "/products", "language" => "pt-BR", "time_zone" => "America/Sao_Paulo" }
    response = post_envelope(shop_app, envelope)

    assert_equal 200, response.status
    assert_equal [["navigate", "/products/1"]], JSON.parse(response.body).fetch("browser")
  end

  def test_an_action_navigates_to_the_location_of_the_redirect_its_endpoint_answered
    response = post_envelope(shop_app, action_envelope(index_token, "checkout"))

    assert_equal 200, response.status
    assert_equal [["navigate", "/receipts/1"]], JSON.parse(response.body).fetch("browser")
  end

  def test_an_action_without_commands_answers_no_browser_key
    response = post_envelope(shop_app, action_envelope(index_token, "buy", "id" => 1))

    refute_includes JSON.parse(response.body).keys, "browser"
  end

  def test_an_action_that_declares_the_event_gets_it_from_the_envelope
    envelope = action_envelope(index_token, "note")
    envelope["event"] = { "type" => "click", "target" => { "id" => "row-3", "data" => { "id" => "3" } } }

    assert_equal "row-3", states(post_envelope(shop_app, envelope))["clicked"]
  end

  def test_an_event_field_of_the_wrong_type_is_nil_and_the_action_still_answers
    envelope = action_envelope(index_token, "note")
    envelope["event"] = { "target" => { "id" => 5 } }
    response = post_envelope(shop_app, envelope)

    assert_equal 200, response.status
    assert_nil states(response)["clicked"]
  end

  def test_an_action_without_the_event_parameter_gets_no_event
    response = post_envelope(shop_app, action_envelope(index_token, "buy", "id" => 1))

    assert_equal 200, response.status
  end

  private

  # The boot of the app sets each view's endpoint, which instance_for needs: it runs before every test, not by chance.
  def setup = shop_app

  def shop_app
    Boto::App.new(namespace: ShopProject, plugins: [], env_name: "test", env: ENV_HASH, error_output: StringIO.new,
                  extensions: [Boto::Web::AppExtension.new], extension_options: { web: {} },
                  project_layout: ShopLayout::LAYOUT)
  end

  def index_token = page_token("/products")

  def show_token(id) = app_snapshot.dump(ShopProject::Views::Products::Show.instance_for(id: id))

  def page_token(path) = get(shop_app, path, BROWSER).body[SNAPSHOT_PATTERN, 1]

  def refresh_envelope(view) = { "v" => 1, "kind" => "refresh", "view" => view, "path" => [], "changed" => {} }

  # The last character of the signature flipped: the snapshot no longer verifies.
  def tampered(token) = token.sub(/.\z/) { |char| char == "a" ? "b" : "a" }

  def states(response) = JSON.parse(response.body).fetch("states")
end
