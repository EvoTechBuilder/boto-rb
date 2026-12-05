# frozen_string_literal: true

require "test_helper"
require "rack/mock"

class PageEndpointTest < Minitest::Test
  class OrderPage < Boto::PageEndpoint
    get "/orders/:id"
    param :id, Integer
    param :page, Integer, default: 1
    state :label, String, required: false

    def mount
      self.label = "pedido #{id}"
    end
  end

  class PrintPage < Boto::PageEndpoint
    layout :print
  end

  class InheritedPage < PrintPage
  end

  class BarePage < Boto::PageEndpoint
    layout false
  end

  class TestMiddleware < Boto::Middleware
  end

  class GuardedPage < Boto::PageEndpoint
    post "/account"
    skip :auth
    authorize { |principal| principal }
    rate_limit limit: 10, period: 60, key: :id
    middleware TestMiddleware
  end

  class MissingPage < Boto::PageEndpoint
    get "/missing/:id"
    param :id, Integer

    def mount = not_found("order #{id} does not exist")
  end

  def test_not_found_in_mount_raises_the_404_of_the_endpoint
    error = assert_raises(Boto::Error::NotFound) { MissingPage.build(id: 7) }

    assert_equal 404, error.status
    assert_equal "order 7 does not exist", error.detail
  end

  def test_build_coerces_params_and_runs_mount
    page = OrderPage.build(id: "7")

    assert_equal 7, page.id
    assert_equal "pedido 7", page.label
  end

  def test_build_uses_the_default_of_an_optional_param
    assert_equal 1, OrderPage.build(id: "7").page
  end

  def test_build_rejects_unknown_attributes
    assert_raises(ArgumentError) { OrderPage.build(id: "7", other: 1) }
  end

  def test_build_rejects_missing_param_like_an_endpoint
    assert_raises(Boto::Error::Unprocessable) { OrderPage.build }
  end

  def test_route_and_params_are_declared_like_an_endpoint
    assert_equal ["GET", "/orders/:id"], OrderPage.route
    assert_equal [:id], OrderPage.path_param_names
    assert_equal [:id, :page], OrderPage.params.names
  end

  def test_skip_authorize_and_rate_limit_are_declared
    assert_equal [:auth], GuardedPage.skipped_plugins
    refute_nil GuardedPage.authorization
    assert_equal 10, GuardedPage.rate_limit_rule.limit
    assert_equal 60, GuardedPage.rate_limit_rule.period
  end

  def test_middleware_is_declared
    assert_equal [TestMiddleware], GuardedPage.middlewares.map(&:first)
  end

  def test_layout_defaults_to_application
    assert_equal :application, OrderPage.layout
    assert_equal :application, Boto::PageEndpoint.layout
  end

  def test_layout_can_be_changed_or_disabled
    assert_equal :print, PrintPage.layout
    assert_equal false, BarePage.layout
  end

  def test_layout_is_inherited_by_subclasses
    assert_equal :print, InheritedPage.layout
  end

  def test_layout_rejects_a_string
    assert_raises(ArgumentError) { Class.new(Boto::PageEndpoint) { layout "print" } }
  end

  def test_instance_for_coerces_the_params_and_skips_the_mount
    page = OrderPage.instance_for(id: "7")

    assert_equal 7, page.id
    assert_equal 1, page.page
    assert_nil page.label
  end

  class CurrencyPage < Boto::PageEndpoint
    get "/currency"
    state :currency, String, required: false

    def mount = self.currency = request.cookies["currency"].to_s

    def remember(value) = set_cookie("currency", value, max_age: 60)
  end

  def test_request_cookies_come_from_the_env_of_the_build
    page = CurrencyPage.build(env: Rack::MockRequest.env_for("/", "HTTP_COOKIE" => "currency=USD"))

    assert_equal "USD", page.currency
  end

  def test_build_without_env_has_no_cookies_and_no_principal
    page = CurrencyPage.build

    assert_equal "", page.currency
    assert_nil page.principal
  end

  def test_principal_is_read_from_the_env
    env = Rack::MockRequest.env_for("/")
    env[Boto::Endpoint::PRINCIPAL_KEY] = "ana"

    assert_equal "ana", CurrencyPage.build(env:).principal
  end

  def test_set_cookie_queues_the_cookie_in_the_env
    env = Rack::MockRequest.env_for("/")
    CurrencyPage.build(env:).remember("BRL")

    assert_equal [[:set, "currency"]], env["boto.web.cookies"].map { |action, name, _options| [action, name] }
  end

  def test_set_cookie_without_request_raises
    assert_raises(ArgumentError) { CurrencyPage.build.remember("BRL") }
  end

  def test_param_and_state_cannot_be_named_env
    assert_raises(ArgumentError) { Class.new(Boto::PageEndpoint) { param :env, String } }
    assert_raises(ArgumentError) { Class.new(Boto::PageEndpoint) { state :env, String } }
  end

  def test_component_has_no_route_methods
    refute Boto::Component.respond_to?(:get)
    refute Boto::Component.respond_to?(:post)
    assert Boto::PageEndpoint.respond_to?(:get)
  end
end
