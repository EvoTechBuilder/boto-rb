# frozen_string_literal: true

require "test_helper"

module MiddlewareListTestMiddlewares
  class A < Boto::Middleware; end
  class B < Boto::Middleware; end
end

class ConfigurationMiddlewareListTest < Minitest::Test
  A = MiddlewareListTestMiddlewares::A
  B = MiddlewareListTestMiddlewares::B

  def list = Boto::Configuration::MiddlewareList.new

  def test_pairs_keep_the_order_and_are_frozen
    middlewares = list
    middlewares.add([A])
    middlewares.add([B])

    pairs = middlewares.to_pairs

    assert_equal [[A, {}], [B, {}]], pairs
    assert_predicate pairs, :frozen?
  end

  def test_an_empty_list_is_an_error
    error = assert_raises(ArgumentError) { list.add([]) }
    assert_equal Boto::Configuration::MIDDLEWARE_LIST_MESSAGE, error.message
  end

  def test_a_class_that_is_not_a_middleware_is_an_error
    assert_raises(ArgumentError) { list.add([String]) }
  end

  def test_a_failed_add_leaves_the_list_as_it_was
    middlewares = list
    middlewares.add([A])

    assert_raises(ArgumentError) { middlewares.add([B, A]) }
    assert_equal [[A, {}]], middlewares.to_pairs
  end
end
