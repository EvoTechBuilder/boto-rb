# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "json"

module ViewFakes
  # Records what it got and answers HTML, as a view extension would.
  class Responder
    attr_reader :calls, :errors

    def initialize
      @calls = []
      @errors = []
    end

    def call(value, env)
      @calls << [value, env]
      [200, { "content-type" => "text/html" }, ["<p>#{value.inspect}</p>"]]
    end

    def error(status, env)
      @errors << [status, env]
      [status, { "content-type" => "text/html" }, ["<h1>#{status}</h1>"]]
    end
  end
end

module ViewShop
  class OrderSchema < Boto::Schema
    field :id, Integer
    field :name, String
  end

  class TickSchema < Boto::Schema
    field :n, Integer
  end

  module Orders
    class Show < Boto::Endpoint
      get "/orders/:id"
      param :id, Integer
      returns OrderSchema

      # secret is not in the schema, so the value the view gets must leave it out.
      def call(id:) = { id: id, name: "Ana", secret: "x" }
    end

    class Search < Boto::Endpoint
      query "/orders/search"
      returns OrderSchema

      def call = { id: 1, name: "Bia" }
    end

    class Create < Boto::Endpoint
      post "/orders"
      returns OrderSchema

      def call = { id: 2, name: "Caio" }
    end

    class Missing < Boto::Endpoint
      get "/orders/missing"
      returns OrderSchema

      def call = raise(Boto::Error::NotFound, "no such order")
    end

    class Failing < Boto::Endpoint
      get "/orders/failing"
      returns OrderSchema

      def call = Boto::Operation::Result.failure(:not_found, "no such order")
    end

    class Nothing < Boto::Endpoint
      get "/orders/nothing"
      returns OrderSchema

      def call = nil
    end

    class Bare < Boto::Endpoint
      get "/orders/bare"

      def call = { ok: true }
    end

    class Live < Boto::Endpoint
      get "/orders/live"
      events tick: TickSchema

      def call = stream { |events| events.close }
    end

    # An endpoint middleware stands in for a plugin layer: its error comes back as a problem+json triple.
    class Deny < Boto::Middleware
      def call(_env) = raise(Boto::Error::Forbidden)
    end

    class Guarded < Boto::Endpoint
      get "/orders/guarded/:id"
      param :id, Integer
      returns OrderSchema

      def call(id:) = { id: id, name: "Gil" }
    end

    class Denied < Boto::Endpoint
      get "/orders/denied"
      returns OrderSchema
      middleware Deny

      def call(id:) = { id: id, name: "Gil" }
    end

    class SignOut < Boto::Endpoint
      get "/orders/sign_out"
      returns OrderSchema
      sets_cookie :hint

      def call
        delete_cookie(:hint)
        raise Boto::Error::Unauthorized
      end
    end

    class Hint < Boto::Endpoint
      get "/orders/hint"
      returns OrderSchema
      sets_cookie :hint

      def call
        set_cookie(:hint, "on")
        { id: 3, name: "Dani" }
      end
    end
  end
end

# Declared outside the namespace the apps discover, so the app never registers it.
class ViewOutsider < Boto::Endpoint
  get "/outsider"
  returns ViewShop::OrderSchema

  def call = { id: 9, name: "Eva" }
end

class Boto::App::EndpointRunnerViewTest < Minitest::Test
  HTML = { "HTTP_ACCEPT" => "text/html" }.freeze
  JSON_ACCEPT = { "HTTP_ACCEPT" => "application/json" }.freeze

  def test_html_request_gets_the_serialized_value_from_the_view
    responder = ViewFakes::Responder.new
    app = boot_with_view(ViewShop::Orders::Show, responder)

    response = get(app, "/orders/7", HTML)

    assert_equal 200, response.status
    assert_equal "text/html", response.headers["content-type"]
    assert_equal [{ id: 7, name: "Ana" }], responder.calls.map(&:first)
  end

  def test_html_request_gets_the_path_params_in_the_env_of_the_view
    responder = ViewFakes::Responder.new
    app = boot_with_view(ViewShop::Orders::Show, responder)

    get(app, "/orders/7", HTML)

    assert_equal({ id: "7" }, responder.calls.first.last[Boto::App::PATH_PARAMS_KEY])
  end

  def test_request_without_accept_gets_json
    responder = ViewFakes::Responder.new
    app = boot_with_view(ViewShop::Orders::Show, responder)

    response = get(app, "/orders/7")

    assert_equal "application/json", response.headers["content-type"]
    assert_equal({ "id" => 7, "name" => "Ana" }, JSON.parse(response.body))
    assert_empty responder.calls
  end

  def test_json_accept_gets_json
    responder = ViewFakes::Responder.new
    app = boot_with_view(ViewShop::Orders::Show, responder)

    response = get(app, "/orders/7", JSON_ACCEPT)

    assert_equal "application/json", response.headers["content-type"]
    assert_empty responder.calls
  end

  def test_json_listed_before_html_gets_json
    responder = ViewFakes::Responder.new
    app = boot_with_view(ViewShop::Orders::Show, responder)

    response = get(app, "/orders/7", "HTTP_ACCEPT" => "application/json, text/html")

    assert_equal "application/json", response.headers["content-type"]
    assert_empty responder.calls
  end

  def test_query_endpoint_gets_html_through_the_view
    responder = ViewFakes::Responder.new
    app = boot_with_view(ViewShop::Orders::Search, responder)

    response = Rack::MockRequest.new(app).request("QUERY", "/orders/search", HTML)

    assert_equal "text/html", response.headers["content-type"]
    assert_equal [{ id: 1, name: "Bia" }], responder.calls.map(&:first)
  end

  def test_nil_return_is_passed_to_the_view_as_nil
    responder = ViewFakes::Responder.new
    app = boot_with_view(ViewShop::Orders::Nothing, responder)

    get(app, "/orders/nothing", HTML)

    assert_equal [nil], responder.calls.map(&:first)
  end

  def test_boto_error_goes_to_the_view_error_on_html
    responder = ViewFakes::Responder.new
    app = boot_with_view(ViewShop::Orders::Missing, responder)

    response = get(app, "/orders/missing", HTML)

    assert_equal 404, response.status
    assert_equal "<h1>404</h1>", response.body
    assert_equal "text/html", response.headers["content-type"]
    assert_equal [404], responder.errors.map(&:first)
    assert_empty responder.calls
  end

  def test_boto_error_on_json_is_still_json
    responder = ViewFakes::Responder.new
    app = boot_with_view(ViewShop::Orders::Missing, responder)

    response = get(app, "/orders/missing", JSON_ACCEPT)

    assert_equal 404, response.status
    assert_equal "application/problem+json", response.headers["content-type"]
    assert_empty responder.errors
  end

  def test_operation_failure_goes_to_the_view_error_with_its_status_and_code
    responder = ViewFakes::Responder.new
    app = boot_with_view(ViewShop::Orders::Failing, responder)

    response = get(app, "/orders/failing", HTML)

    assert_equal 404, response.status
    assert_equal [404], responder.errors.map(&:first)
  end

  def test_a_denied_request_goes_to_the_view_error_on_html
    responder = ViewFakes::Responder.new
    app = boot_with_view(ViewShop::Orders::Denied, responder)

    response = get(app, "/orders/denied", HTML)

    assert_equal 403, response.status
    assert_equal "text/html", response.headers["content-type"]
  end

  def test_invalid_param_goes_to_the_view_error_on_html
    responder = ViewFakes::Responder.new
    app = boot_with_view(ViewShop::Orders::Guarded, responder)

    response = get(app, "/orders/guarded/abc", HTML)

    assert_equal 422, response.status
    assert_equal [422], responder.errors.map(&:first)
  end

  def test_cookies_set_by_the_endpoint_reach_the_html_response
    responder = ViewFakes::Responder.new
    app = boot_with_view(ViewShop::Orders::Hint, responder)

    response = get(app, "/orders/hint", HTML)

    assert_match(/hint=on/, response.headers["set-cookie"])
    assert_equal "text/html", response.headers["content-type"]
  end

  def test_cookies_queued_before_an_error_reach_the_error_page_once
    responder = ViewFakes::Responder.new
    app = boot_with_view(ViewShop::Orders::SignOut, responder)

    response = get(app, "/orders/sign_out", HTML)

    assert_equal 401, response.status
    assert_equal "text/html", response.headers["content-type"]
    assert_equal 1, Array(response.headers["set-cookie"]).join("\n").scan("hint=").size
  end

  def test_endpoint_without_view_is_unchanged_on_html
    app = boot_plain

    response = get(app, "/orders/7", HTML)

    assert_equal "application/json", response.headers["content-type"]
    assert_equal({ "id" => 7, "name" => "Ana" }, JSON.parse(response.body))
  end

  def test_attach_view_keeps_the_route_single
    responder = ViewFakes::Responder.new
    app = boot_with_view(ViewShop::Orders::Show, responder)

    assert_equal 1, app.endpoints.count { |endpoint| endpoint == ViewShop::Orders::Show }
  end

  def test_refuses_an_endpoint_that_is_not_of_the_app
    error = assert_raises(Boto::App::BootError) { boot_with_view(ViewOutsider, ViewFakes::Responder.new) }

    assert_includes error.message, "ViewOutsider"
  end

  def test_refuses_a_verb_that_is_not_get_or_query
    error = assert_raises(Boto::App::BootError) { boot_with_view(ViewShop::Orders::Create, ViewFakes::Responder.new) }

    assert_includes error.message, "ViewShop::Orders::Create"
    assert_includes error.message, "POST"
  end

  def test_refuses_an_endpoint_without_returns
    error = assert_raises(Boto::App::BootError) { boot_with_view(ViewShop::Orders::Bare, ViewFakes::Responder.new) }

    assert_includes error.message, "ViewShop::Orders::Bare"
    assert_includes error.message, "returns"
  end

  def test_refuses_an_endpoint_with_events
    error = assert_raises(Boto::App::BootError) { boot_with_view(ViewShop::Orders::Live, ViewFakes::Responder.new) }

    assert_includes error.message, "ViewShop::Orders::Live"
    assert_includes error.message, "events"
  end

  def test_refuses_a_view_already_attached
    error = assert_raises(Boto::App::BootError) do
      Boto::App.new(namespace: ViewShop, env_name: "production", error_output: StringIO.new,
                    extensions: [attaching(ViewShop::Orders::Show, ViewFakes::Responder.new),
                                 attaching(ViewShop::Orders::Show, ViewFakes::Responder.new)])
    end

    assert_includes error.message, "ViewShop::Orders::Show"
    assert_includes error.message, "already"
  end

  private

  def get(app, path, headers = {})
    Rack::MockRequest.new(app).get(path, headers)
  end

  def boot_with_view(endpoint, responder)
    Boto::App.new(namespace: ViewShop, env_name: "production", error_output: StringIO.new,
                  extensions: [attaching(endpoint, responder)])
  end

  def boot_plain
    Boto::App.new(namespace: ViewShop, env_name: "production", error_output: StringIO.new)
  end

  def attaching(endpoint, responder)
    ->(builder) { builder.attach_view(endpoint, responder) }
  end
end
