# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Warnings::MemoryRateLimitTest < Minitest::Test
  PROJECT = "painel"
  MESSAGE = format(Boto::CLI::Warnings::MemoryRateLimit::MESSAGE, project: PROJECT)

  # The production configuration as the warning reads it: declared? and options_of are all it uses.
  Declared = Data.define(:options) do
    def declared?(name) = name == :rate_limit && !options.nil?
    def options_of(_name) = options
  end

  def test_rate_limit_without_store_warns
    assert_equal [MESSAGE], warnings_for(limit: 10, period: 60)
  end

  def test_rate_limit_with_nil_store_warns
    assert_equal [MESSAGE], warnings_for(limit: 10, period: 60, store: nil)
  end

  def test_rate_limit_with_another_store_does_not_warn
    assert_empty warnings_for(limit: 10, period: 60, store: Object.new)
  end

  def test_without_rate_limit_there_is_nothing_to_say
    assert_empty Boto::CLI::Warnings::MemoryRateLimit.new(project: PROJECT,
                                                          configuration: Declared.new(options: nil)).warnings
  end

  def test_without_a_configuration_there_is_nothing_to_say
    assert_empty Boto::CLI::Warnings::MemoryRateLimit.new(project: PROJECT, configuration: nil).warnings
  end

  private

  def warnings_for(options)
    Boto::CLI::Warnings::MemoryRateLimit.new(project: PROJECT, configuration: Declared.new(options:)).warnings
  end
end
