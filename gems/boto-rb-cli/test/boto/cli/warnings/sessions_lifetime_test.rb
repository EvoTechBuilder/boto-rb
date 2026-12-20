# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Warnings::SessionsLifetimeTest < Minitest::Test
  PROJECT = "painel"
  MESSAGE = format(Boto::CLI::Warnings::SessionsLifetime::MESSAGE, project: PROJECT)

  # The production configuration as the warning reads it: declared? and options_of are all it uses.
  Declared = Data.define(:options) do
    def declared?(name) = name == :sessions && !options.nil?
    def options_of(_name) = options
  end

  def test_sessions_without_lifetime_warns
    assert_equal [MESSAGE], warnings_for({})
  end

  def test_sessions_with_expire_after_does_not_warn
    assert_empty warnings_for(expire_after: 8 * 3600)
  end

  def test_sessions_with_max_age_does_not_warn
    assert_empty warnings_for(max_age: 24 * 3600)
  end

  def test_sessions_with_both_does_not_warn
    assert_empty warnings_for(expire_after: 8 * 3600, max_age: 24 * 3600)
  end

  def test_without_sessions_there_is_nothing_to_say
    assert_empty Boto::CLI::Warnings::SessionsLifetime.new(project: PROJECT,
                                                           configuration: Declared.new(options: nil)).warnings
  end

  def test_without_a_configuration_there_is_nothing_to_say
    assert_empty Boto::CLI::Warnings::SessionsLifetime.new(project: PROJECT, configuration: nil).warnings
  end

  private

  def warnings_for(options)
    Boto::CLI::Warnings::SessionsLifetime.new(project: PROJECT, configuration: Declared.new(options:)).warnings
  end
end
