# frozen_string_literal: true

require "test_helper"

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

  def test_component_has_no_route_methods
    refute Boto::Component.respond_to?(:get)
    refute Boto::Component.respond_to?(:post)
    assert Boto::PageEndpoint.respond_to?(:get)
  end
end
