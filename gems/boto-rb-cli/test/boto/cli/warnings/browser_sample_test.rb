# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Warnings::BrowserSampleTest < Minitest::Test
  # Only what the warning reads: the options of each declared plugin.
  Configuration = Struct.new(:declarations) do
    def options_of(name) = declarations[name]
  end

  PROJECT = "painel"

  def test_a_full_browser_sample_warns
    warnings = warnings_for(Configuration.new({ telemetry: { browser: { sample: 1 } } }))

    assert_equal [format(Boto::CLI::Warnings::BrowserSample::MESSAGE, project: PROJECT)], warnings
  end

  def test_a_fraction_the_default_or_no_browser_does_not_warn
    [{ browser: { sample: 0.2 } }, { browser: {} }, {}].each do |options|
      assert_empty warnings_for(Configuration.new({ telemetry: options }))
    end
    assert_empty warnings_for(Configuration.new({}))
    assert_empty warnings_for(nil)
  end

  private

  def warnings_for(configuration)
    Boto::CLI::Warnings::BrowserSample.new(project: PROJECT, configuration: configuration).warnings
  end
end
