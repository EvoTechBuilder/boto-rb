# frozen_string_literal: true

require "test_helper"

class ConfigurationStreamsTest < Minitest::Test
  def config = Boto::Configuration.new(env_name: "test")

  def test_defaults_when_streams_is_not_called
    settings = config.streams

    assert_equal 15, settings.heartbeat
    assert_equal 3600, settings.max_duration
    assert_equal 1_000, settings.max_connections
    assert_equal 20, settings.max_per_client
    assert_equal 100, settings.queue_size
  end

  def test_settings_are_immutable
    settings = config.streams

    assert_predicate settings, :frozen?
    refute_respond_to settings, :heartbeat=
  end

  def test_streams_declares_every_option
    settings = config.streams(heartbeat: 5, max_duration: 60, max_connections: 10, max_per_client: 2, queue_size: 7)
                     .streams

    assert_equal [5, 60, 10, 2, 7], settings.to_h.values
  end

  def test_streams_accepts_float_durations
    assert_in_delta(0.5, config.streams(heartbeat: 0.5).streams.heartbeat)
    assert_in_delta(1.5, config.streams(max_duration: 1.5).streams.max_duration)
  end

  def test_streams_keeps_the_options_it_does_not_name
    configuration = config.streams(max_connections: 50)
    configuration.streams(heartbeat: 3)

    assert_equal 3, configuration.streams.heartbeat
    assert_equal 50, configuration.streams.max_connections
    assert_equal 20, configuration.streams.max_per_client
  end

  def test_streams_returns_the_configuration_for_chaining
    configuration = config

    assert_same configuration, configuration.streams(queue_size: 1)
  end

  def test_streams_rejects_a_number_that_is_not_positive
    [0, -1, "15", nil].each do |value|
      error = assert_raises(ArgumentError) { config.streams(heartbeat: value) }
      assert_equal "streams: heartbeat must be a positive number", error.message
    end
    assert_raises(ArgumentError) { config.streams(max_duration: 0) }
  end

  def test_streams_rejects_an_integer_option_that_is_not_a_positive_integer
    %i[max_connections max_per_client queue_size].each do |key|
      [0, -1, 1.5, "10", nil].each do |value|
        error = assert_raises(ArgumentError) { config.streams(key => value) }
        assert_equal "streams: #{key} must be a positive Integer", error.message
      end
    end
  end

  def test_max_per_client_above_max_connections_is_an_error
    error = assert_raises(ArgumentError) { config.streams(max_connections: 5, max_per_client: 6) }

    assert_equal "streams: max_per_client (6) cannot be above max_connections (5)", error.message
  end

  def test_max_per_client_equal_to_max_connections_is_allowed
    assert_equal 5, config.streams(max_connections: 5, max_per_client: 5).streams.max_per_client
  end

  def test_lowering_max_connections_below_the_default_client_limit_is_an_error
    assert_raises(ArgumentError) { config.streams(max_connections: 10) }
  end

  def test_refused_call_changes_nothing
    configuration = config.streams(queue_size: 9)

    assert_raises(ArgumentError) { configuration.streams(queue_size: 0, heartbeat: 1) }
    assert_equal 9, configuration.streams.queue_size
    assert_equal 15, configuration.streams.heartbeat
  end

  def test_unknown_option_is_an_error
    assert_raises(ArgumentError) { config.streams(timeout: 1) }
  end

  def test_declarations_after_the_plugins_are_built_are_an_error
    configuration = config
    configuration.plugins

    assert_raises(ArgumentError) { configuration.streams(queue_size: 1) }
    assert_equal 100, configuration.streams.queue_size
  end
end
