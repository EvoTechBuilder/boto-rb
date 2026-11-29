# frozen_string_literal: true

require "test_helper"

class ConfigurationApiVersionTest < Minitest::Test
  def config = Boto::Configuration.new(env_name: "test")

  def test_api_version_keeps_its_options_by_name
    versions = config.api_version(:v1, deprecated: true, sunset: "2027-06-30").api_versions

    assert_equal({ v1: { deprecated: true, sunset: "2027-06-30" } }, versions)
  end

  def test_api_version_accepts_a_string_name_and_defaults_to_current
    assert_equal({ v2: { deprecated: false, sunset: nil } }, config.api_version("v2").api_versions)
  end

  def test_api_versions_is_frozen
    assert_predicate config.api_version(:v1).api_versions, :frozen?
  end

  def test_declaring_the_same_version_twice_is_an_error
    configuration = config.api_version(:v1)
    error = assert_raises(ArgumentError) { configuration.api_version(:v1, deprecated: true) }

    assert_equal "api_version :v1 already declared", error.message
  end

  def test_invalid_declaration_is_rejected
    assert_raises(ArgumentError) { config.api_version(:v0) }
    assert_raises(ArgumentError) { config.api_version(:v1, sunset: "2027-06-30") }
  end

  def test_api_version_after_the_plugins_are_built_is_an_error
    configuration = config
    configuration.plugins

    assert_raises(ArgumentError) { configuration.api_version(:v1) }
  end
end
