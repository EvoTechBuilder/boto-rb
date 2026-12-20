# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Warnings::SignatureToleranceTest < Minitest::Test
  PROJECT = "painel"
  SECRET = "s" * 32
  MESSAGE = Boto::CLI::Warnings::SignatureTolerance::MESSAGE

  # The production configuration as the warning reads it: declared? and options_of are all it uses.
  Declared = Data.define(:options) do
    def declared?(name) = name == :auth && !options.nil?
    def options_of(_name) = options
  end

  def test_principal_signature_without_tolerance_warns
    assert_equal [format(MESSAGE, project: PROJECT, name: ":signature")],
                 warnings_for(strategy: :signature, secret: SECRET)
  end

  def test_principal_signature_with_tolerance_does_not_warn
    assert_empty warnings_for(strategy: :signature, secret: SECRET, tolerance: 300)
  end

  def test_named_signature_without_tolerance_warns
    options = { strategy: :bearer, strategies: { admin: { strategy: :signature, secret: SECRET } } }

    assert_equal [format(MESSAGE, project: PROJECT, name: ":admin")], warnings_for(options)
  end

  def test_jwt_strategy_does_not_warn
    assert_empty warnings_for(strategy: :jwt, algorithms: %w[HS256], secret: SECRET)
  end

  def test_without_auth_there_is_nothing_to_say
    assert_empty Boto::CLI::Warnings::SignatureTolerance.new(project: PROJECT,
                                                             configuration: Declared.new(options: nil)).warnings
  end

  def test_without_a_configuration_there_is_nothing_to_say
    assert_empty Boto::CLI::Warnings::SignatureTolerance.new(project: PROJECT, configuration: nil).warnings
  end

  private

  def warnings_for(options)
    Boto::CLI::Warnings::SignatureTolerance.new(project: PROJECT, configuration: Declared.new(options:)).warnings
  end
end
