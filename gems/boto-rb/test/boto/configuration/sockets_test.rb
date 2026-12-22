# frozen_string_literal: true

require "test_helper"

class ConfigurationSocketsTest < Minitest::Test
  NOT_POSITIVE_INTEGERS = [0, -1, 1.5, "10", nil].freeze

  def config = Boto::Configuration.new(env_name: "test")

  def test_defaults_when_sockets_is_not_called
    settings = config.sockets

    assert_equal [], settings.origins
    assert_equal 64 * 1024, settings.max_message_size
    assert_equal 50, settings.messages_per_second
  end

  def test_settings_are_immutable
    settings = config.sockets

    assert_predicate settings, :frozen?
    assert_predicate settings.origins, :frozen?
    refute_respond_to settings, :origins=
  end

  def test_sockets_declares_every_option
    settings = config.sockets(origins: ["https://painel.loja.com"], max_message_size: 10, messages_per_second: 5)
                     .sockets

    assert_equal [["https://painel.loja.com"], 10, 5], settings.to_h.values
  end

  def test_sockets_keeps_the_options_it_does_not_name
    configuration = config.sockets(origins: ["https://painel.loja.com"])
    configuration.sockets(messages_per_second: 3)

    assert_equal ["https://painel.loja.com"], configuration.sockets.origins
    assert_equal 64 * 1024, configuration.sockets.max_message_size
    assert_equal 3, configuration.sockets.messages_per_second
  end

  def test_sockets_returns_the_configuration_for_chaining
    configuration = config

    assert_same configuration, configuration.sockets(max_message_size: 1)
  end

  def test_max_message_size_and_messages_per_second_must_be_positive_integers
    %i[max_message_size messages_per_second].each do |key|
      NOT_POSITIVE_INTEGERS.each do |value|
        error = assert_raises(ArgumentError) { config.sockets(key => value) }
        assert_equal "sockets: #{key} must be a positive Integer", error.message
      end
    end
  end

  def test_origins_must_be_an_array_of_strings
    [nil, "https://painel.loja.com", [nil], [:painel]].each do |value|
      error = assert_raises(ArgumentError) { config.sockets(origins: value) }
      assert_equal "sockets: origins must be an Array of Strings", error.message
    end
  end

  def test_wildcard_origin_has_its_own_message
    ["*", "https://*.loja.com"].each do |origin|
      error = assert_raises(ArgumentError) { config.sockets(origins: [origin]) }
      assert_equal 'sockets: origins does not accept "*": list each origin', error.message
    end
  end

  def test_invalid_origins_are_refused
    [
      "painel.loja.com", "ftp://painel.loja.com", "https://", "https:painel", "https://painel.loja.com/",
      "https://painel.loja.com/app", "https://painel.loja.com?x=1", "https://painel.loja.com#top",
      "https://user@painel.loja.com", "https://painel loja.com", "https://painel.loja.com:abc"
    ].each do |origin|
      error = assert_raises(ArgumentError) { config.sockets(origins: [origin]) }
      assert_equal "sockets: invalid origin #{origin.inspect} (expected scheme://host[:port])", error.message
    end
  end

  def test_origins_are_normalized_without_the_default_port
    origins = config.sockets(origins: ["HTTPS://Painel.Loja.com:443", "http://localhost:3000", "http://a.com:80"])
                    .sockets.origins

    assert_equal ["https://painel.loja.com", "http://localhost:3000", "http://a.com"], origins
  end

  def test_origins_are_unique_frozen_strings
    origins = config.sockets(origins: ["https://a.com", "HTTPS://A.com:443"]).sockets.origins

    assert_equal ["https://a.com"], origins
    assert_predicate origins, :frozen?
    assert_predicate origins.first, :frozen?
  end

  def test_refused_call_changes_nothing
    configuration = config.sockets(messages_per_second: 9)

    assert_raises(ArgumentError) do
      configuration.sockets(messages_per_second: 0, origins: ["https://a.com/x"])
    end
    assert_equal 9, configuration.sockets.messages_per_second
    assert_equal [], configuration.sockets.origins
  end

  def test_unknown_option_is_an_error
    assert_raises(ArgumentError) { config.sockets(timeout: 1) }
  end

  def test_declarations_after_the_plugins_are_built_are_an_error
    configuration = config
    configuration.plugins

    assert_raises(ArgumentError) { configuration.sockets(max_message_size: 1) }
    assert_equal 64 * 1024, configuration.sockets.max_message_size
  end
end
