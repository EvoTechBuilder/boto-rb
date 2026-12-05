# frozen_string_literal: true

require "test_helper"

class ConfigurationWebTest < Minitest::Test
  def config = Boto::Configuration.new(env_name: "test")

  def test_starts_without_options
    assert_empty config.web
    assert_predicate config.web, :frozen?
  end

  def test_web_keeps_the_raw_options
    assert_equal({ snapshot_ttl: 60 }, config.web(snapshot_ttl: 60).web)
  end

  def test_web_merges_across_calls_and_the_later_value_wins
    configuration = config.web(snapshot_ttl: 60).web(snapshot_ttl: 120, other: 1)

    assert_equal({ snapshot_ttl: 120, other: 1 }, configuration.web)
  end

  def test_web_returns_the_configuration_for_chaining
    configuration = config

    assert_same configuration, configuration.web(snapshot_ttl: 60)
  end

  def test_web_after_the_build_is_an_error
    configuration = config
    configuration.plugins

    assert_raises(ArgumentError) { configuration.web(snapshot_ttl: 60) }
  end
end
