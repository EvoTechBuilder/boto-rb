# frozen_string_literal: true

require "test_helper"

class ComponentArgsCart < Boto::Component
  arg :index, Integer, min: 0
  action def remove(index:)
    index
  end

  arg :coupon, String
  arg :percent, Integer, max: 100
  action def apply(coupon:, percent:)
    [coupon, percent]
  end
end

class ComponentArgumentsTest < Minitest::Test
  def test_each_arg_binds_to_the_action_right_below_it
    assert_equal({ index: 3 }, ComponentArgsCart.coerce_args(:remove, { index: 3 }))
    assert_equal({ coupon: "SAVE", percent: 10 }, ComponentArgsCart.coerce_args(:apply, { coupon: "SAVE", percent: 10 }))
  end

  def test_coerce_args_coerces_strings_to_the_declared_type
    assert_equal({ index: 3 }, ComponentArgsCart.coerce_args(:remove, { index: "3" }))
  end

  def test_coerce_args_applies_the_constraints
    error = assert_raises(Boto::Types::Invalid) { ComponentArgsCart.coerce_args(:remove, { index: "-1" }) }

    assert_equal ["index"], error.errors.map { |e| e[:path] }
    assert_match(/greater than or equal to 0/, error.message)
  end

  def test_coerce_args_joins_the_errors_of_every_arg
    error = assert_raises(Boto::Types::Invalid) do
      ComponentArgsCart.coerce_args(:apply, { coupon: nil, percent: "abc" })
    end

    assert_equal %w[coupon percent], error.errors.map { |e| e[:path] }
    assert_match(/coupon: /, error.message)
    assert_match(/percent: /, error.message)
  end

  def test_coerce_args_rejects_an_unknown_action
    assert_raises(ArgumentError) { ComponentArgsCart.coerce_args(:missing, {}) }
  end

  def test_keyword_without_arg_raises
    error = assert_raises(ArgumentError) do
      Class.new(Boto::Component) do
        arg :a, Integer
        action def run(a:, b:)
          [a, b]
        end
      end
    end

    assert_match(/:b/, error.message)
  end

  def test_arg_without_keyword_raises
    error = assert_raises(ArgumentError) do
      Class.new(Boto::Component) do
        arg :a, Integer
        arg :extra, Integer
        action def run(a:)
          a
        end
      end
    end

    assert_match(/:extra/, error.message)
  end

  def test_rest_keyword_is_refused
    error = assert_raises(ArgumentError) do
      Class.new(Boto::Component) do
        action def run(**options)
          options
        end
      end
    end

    assert_match(/rest/, error.message)
  end

  def test_arg_before_another_declaration_raises
    error = assert_raises(ArgumentError) do
      Class.new(Boto::Component) do
        arg :a, Integer
        state :n, Integer
      end
    end

    assert_match(/no action def/, error.message)
  end

  # A View extends Endpoint::Dsl::Security, which has its own keyword_names: the action keywords must not collide with it.
  def test_a_view_action_declares_its_args_without_error
    klass = Class.new(Boto::PageEndpoint) do
      get "/arguments-view"
      arg :x, Integer
      action def m(x:)
        x
      end
    end

    assert_equal({ x: 2 }, klass.coerce_args(:m, { x: "2" }))
  end

  def test_action_without_args_has_no_arguments
    klass = Class.new(Boto::Component) do
      action def reset
        nil
      end
    end

    assert_equal({}, klass.coerce_args(:reset, {}))
  end
end
