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
end
