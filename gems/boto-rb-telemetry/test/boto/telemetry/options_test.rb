# frozen_string_literal: true

require "test_helper"

class OptionsTest < Minitest::Test
  def test_list_accepts_an_array
    assert_equal ["token"], Boto::Telemetry::Options.list(:filter, ["token"])
  end

  def test_list_names_the_option_otherwise
    error = assert_raises(ArgumentError) { Boto::Telemetry::Options.list(:filter, "token") }

    assert_includes error.message, "filter"
  end

  def test_boolean_accepts_only_true_or_false
    assert_equal false, Boto::Telemetry::Options.boolean(:metrics, false)

    error = assert_raises(ArgumentError) { Boto::Telemetry::Options.boolean(:metrics, nil) }
    assert_includes error.message, "metrics"
  end

  def test_threshold_accepts_false_or_an_integer_of_two_or_more
    assert_equal false, Boto::Telemetry::Options.threshold(:n_plus_one, false)
    assert_equal 2, Boto::Telemetry::Options.threshold(:n_plus_one, 2)
  end

  def test_threshold_rejects_other_values
    [1, true, "5"].each do |value|
      error = assert_raises(ArgumentError) { Boto::Telemetry::Options.threshold(:n_plus_one, value) }
      assert_includes error.message, "n_plus_one"
    end
  end
end
