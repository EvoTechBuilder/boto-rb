# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Warnings::JwtClaimsTest < Minitest::Test
  PROJECT = "painel"
  SECRET = "s" * 32
  MESSAGE = Boto::CLI::Warnings::JwtClaims::MESSAGE

  # The production configuration as the warning reads it: declared? and options_of are all it uses.
  Declared = Data.define(:options) do
    def declared?(name) = name == :auth && !options.nil?
    def options_of(_name) = options
  end

  def test_principal_jwt_without_issuer_and_audience_warns_for_each
    assert_equal [claim_message(":jwt", "issuer"), claim_message(":jwt", "audience")],
                 warnings_for(strategy: :jwt, algorithms: %w[HS256], secret: SECRET)
  end

  def test_principal_jwt_with_issuer_and_audience_does_not_warn
    assert_empty warnings_for(strategy: :jwt, algorithms: %w[HS256], secret: SECRET,
                              issuer: "loja", audience: "pedidos")
  end

  def test_named_jwt_without_audience_warns
    options = { strategy: :bearer, strategies: { admin: { strategy: :jwt, algorithms: %w[HS256], secret: SECRET,
                                                          issuer: "loja" } } }

    assert_equal [claim_message(":admin", "audience")], warnings_for(options)
  end

  def test_signature_strategy_does_not_warn
    assert_empty warnings_for(strategy: :signature, secret: SECRET)
  end

  def test_without_auth_there_is_nothing_to_say
    assert_empty Boto::CLI::Warnings::JwtClaims.new(project: PROJECT,
                                                    configuration: Declared.new(options: nil)).warnings
  end

  def test_without_a_configuration_there_is_nothing_to_say
    assert_empty Boto::CLI::Warnings::JwtClaims.new(project: PROJECT, configuration: nil).warnings
  end

  private

  def claim_message(name, claim) = format(MESSAGE, project: PROJECT, name:, claim:)

  def warnings_for(options)
    Boto::CLI::Warnings::JwtClaims.new(project: PROJECT, configuration: Declared.new(options:)).warnings
  end
end
