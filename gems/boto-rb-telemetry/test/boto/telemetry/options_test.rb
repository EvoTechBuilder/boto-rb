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

  def test_browser_is_off_when_nil_or_false
    assert_nil Boto::Telemetry::Options.browser_settings(nil, development: false)
    assert_nil Boto::Telemetry::Options.browser_settings(false, development: true)
  end

  def test_browser_defaults_sample_to_every_page_in_development_and_a_tenth_elsewhere
    development = Boto::Telemetry::Options.browser_settings({}, development: true)
    production = Boto::Telemetry::Options.browser_settings({}, development: false)

    assert_equal [1.0, 0.1], [development[:sample], production[:sample]]
  end

  def test_browser_defaults_trace_sample_and_routes
    settings = Boto::Telemetry::Options.browser_settings({}, development: false)

    assert_equal({ sample: 0.1, trace_sample: 0.01, routes: 200 }, settings)
  end

  def test_browser_takes_the_given_values
    settings = Boto::Telemetry::Options.browser_settings({ sample: 0.5, trace_sample: 0, routes: 3 },
                                                         development: false)

    assert_equal({ sample: 0.5, trace_sample: 0.0, routes: 3 }, settings)
  end

  def test_browser_rejects_unknown_keys_and_wrong_values
    {
      { sampel: 0.5 } => "unknown browser option :sampel",
      { sample: 1.5 } => "browser sample must be a number between 0 and 1",
      { trace_sample: "0.1" } => "browser trace_sample must be a number between 0 and 1",
      { routes: 0 } => "browser routes must be a positive Integer",
      "sample" => "browser must be a Hash"
    }.each do |value, message|
      error = assert_raises(ArgumentError) { Boto::Telemetry::Options.browser_settings(value, development: false) }
      assert_includes error.message, message
    end
  end
end
