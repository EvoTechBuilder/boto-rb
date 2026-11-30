# frozen_string_literal: true

require "test_helper"

module EndpointMiddlewareTestClasses
  class Audit < Boto::Middleware; end

  class Timing < Boto::Middleware; end
end

module Boto
  class EndpointMiddlewareTest < Minitest::Test
    def test_middleware_declares_class_and_options_in_order
      endpoint = Class.new(Boto::Endpoint) do
        middleware EndpointMiddlewareTestClasses::Audit
        middleware EndpointMiddlewareTestClasses::Timing, action: "x"
      end
      assert_equal [[EndpointMiddlewareTestClasses::Audit, {}], [EndpointMiddlewareTestClasses::Timing, { action: "x" }]],
                   endpoint.middlewares
    end

    def test_middlewares_list_is_frozen
      endpoint = Class.new(Boto::Endpoint) { middleware EndpointMiddlewareTestClasses::Audit }
      assert_predicate endpoint.middlewares, :frozen?
    end

    def test_middleware_options_are_frozen
      endpoint = Class.new(Boto::Endpoint) { middleware EndpointMiddlewareTestClasses::Audit, action: "x" }
      _klass, options = endpoint.middlewares.first
      assert_predicate options, :frozen?
    end

    def test_middlewares_is_empty_frozen_constant_without_declaration
      endpoint = Class.new(Boto::Endpoint)
      assert_equal [], endpoint.middlewares
      assert_predicate endpoint.middlewares, :frozen?
      assert_same Boto::Endpoint::NO_MIDDLEWARES, endpoint.middlewares
    end

    def test_non_middleware_classes_raise_argument_error
      [String, Object, EndpointMiddlewareTestClasses::Audit.new(nil), nil, :audit].each do |value|
        error = assert_raises(ArgumentError) { Class.new(Boto::Endpoint) { middleware value } }
        assert_equal "middleware #{value.inspect} is not a Boto::Middleware subclass", error.message
      end
    end

    def test_duplicate_middleware_raises_argument_error
      error = assert_raises(ArgumentError) do
        Class.new(Boto::Endpoint) do
          middleware EndpointMiddlewareTestClasses::Audit
          middleware EndpointMiddlewareTestClasses::Audit, action: "x"
        end
      end
      assert_equal "middleware EndpointMiddlewareTestClasses::Audit already declared", error.message
    end

    def test_subclass_does_not_inherit_middlewares
      parent = Class.new(Boto::Endpoint) { middleware EndpointMiddlewareTestClasses::Audit }
      child = Class.new(parent)
      assert_equal [], child.middlewares
      assert_equal 1, parent.middlewares.size
    end
  end
end
