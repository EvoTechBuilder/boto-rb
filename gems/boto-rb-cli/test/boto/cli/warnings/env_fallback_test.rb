# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Warnings::EnvFallbackTest < Minitest::Test
  PATH = "apps/painel/config"
  MESSAGE = "apps/painel/config reads CORP_ISSUER, CORP_CLIENT_ID, which production does not set here; " \
            "checked with the values of development's .env files."

  def test_keys_read_from_the_development_files_get_the_warning
    warnings = Boto::CLI::Warnings::EnvFallback.new(path: PATH, keys: %w[CORP_ISSUER CORP_CLIENT_ID]).warnings

    assert_equal [MESSAGE], warnings
  end

  def test_no_keys_no_warning
    assert_empty Boto::CLI::Warnings::EnvFallback.new(path: PATH, keys: []).warnings
  end
end
