# frozen_string_literal: true

require "test_helper"

module ConfigurationMiddlewareTestMiddlewares
  class A < Boto::Middleware; end
  class B < Boto::Middleware; end
  class C < Boto::Middleware; end
end

class ConfigurationMiddlewareTest < Minitest::Test
  A = ConfigurationMiddlewareTestMiddlewares::A
  B = ConfigurationMiddlewareTestMiddlewares::B

  def config = Boto::Configuration.new(env_name: "test")

  def test_middlewares_keep_the_declared_order_and_are_frozen
    middlewares = config.middleware([A, B]).middlewares

    assert_equal [[A, {}], [B, {}]], middlewares
    assert_predicate middlewares, :frozen?
  end

  def test_a_second_call_appends_to_the_end
    configuration = config.middleware([A]).middleware([B])

    assert_equal [[A, {}], [B, {}]], configuration.middlewares
  end

  def test_middlewares_without_declaration_is_an_empty_frozen_list
    middlewares = config.middlewares

    assert_equal [], middlewares
    assert_predicate middlewares, :frozen?
  end

  def test_a_value_that_is_not_an_array_is_an_error
    [A, nil, {}, "A"].each do |value|
      assert_raises(ArgumentError) { config.middleware(value) }
    end
  end

  def test_an_empty_array_is_an_error
    assert_raises(ArgumentError) { config.middleware([]) }
  end

  def test_an_item_that_is_not_a_middleware_subclass_is_an_error
    [String, Class.new, Object.new, Boto::Middleware].each do |item|
      error = assert_raises(ArgumentError) { config.middleware([A, item]) }

      assert_includes error.message, item.inspect
    end
  end

  def test_the_same_class_twice_in_one_array_is_an_error
    error = assert_raises(ArgumentError) { config.middleware([A, A]) }

    assert_equal "middleware #{A.inspect} already added", error.message
  end

  def test_the_same_class_in_a_later_call_is_an_error
    configuration = config.middleware([A])

    assert_raises(ArgumentError) { configuration.middleware([B, A]) }
    assert_equal [[A, {}]], configuration.middlewares
  end

  def test_declarations_after_the_plugins_are_built_are_an_error
    configuration = config
    configuration.plugins

    assert_raises(ArgumentError) { configuration.middleware([A]) }
  end

  def test_middleware_returns_the_configuration
    configuration = config

    assert_same configuration, configuration.middleware([A])
  end
end
