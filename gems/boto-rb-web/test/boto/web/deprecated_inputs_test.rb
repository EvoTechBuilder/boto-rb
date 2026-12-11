# frozen_string_literal: true

require "test_helper"

# The boot warning for `input`: one line per class, at its first declaration, in development and test only.
class Boto::Web::DeprecatedInputsTest < Minitest::Test
  def test_warns_one_line_per_class_with_its_first_declaration
    line = __LINE__ + 2
    label = Class.new(Boto::Component) do
      input :title, String
      input :subtitle, String
    end

    assert_equal ["#{__FILE__}:#{line}: input is deprecated, use prop :title (removed in 3.0)\n"],
                 run_check([label])
  end

  def test_warns_once_for_each_class_that_declares_input
    first = Class.new(Boto::Component) { input :title, String }
    second = Class.new(Boto::Component) { input :name, String }

    assert_equal 2, run_check([first, second]).size
  end

  def test_a_class_with_only_props_does_not_warn
    label = Class.new(Boto::Component) { prop :title, String }

    assert_empty run_check([label])
  end

  def test_checked_only_in_development_and_test
    assert Boto::Web::DeprecatedInputs.checked?("development")
    assert Boto::Web::DeprecatedInputs.checked?("test")
    refute Boto::Web::DeprecatedInputs.checked?("production")
  end

  private

  def run_check(components)
    warnings = []
    Boto::Web::DeprecatedInputs.new(components, warn: ->(message) { warnings << message }).call
    warnings
  end
end
