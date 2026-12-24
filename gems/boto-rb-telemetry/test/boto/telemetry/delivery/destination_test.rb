# frozen_string_literal: true

require "test_helper"

class DestinationTest < Minitest::Test
  URL = "http://borda:3000"
  TOKEN = "secret-token"

  def destination(env = {}, env_name: "production", transport: nil)
    Boto::Telemetry::Delivery::Destination.new(env:, env_name:, transport:)
  end

  def test_a_given_transport_gets_a_local_sender
    assert_kind_of Boto::Telemetry::Delivery::LocalSender, destination(transport: ->(_batch) {}).build
  end

  def test_development_gets_a_local_sender_to_the_gateway_of_the_process
    assert_kind_of Boto::Telemetry::Delivery::LocalSender, destination(env_name: "development").build
  end

  def test_the_monitor_url_gets_the_http_sender
    sender = destination({ "BOTO_MONITOR_URL" => URL, "BOTO_MONITOR_TOKEN" => TOKEN }).build

    assert_kind_of Boto::Telemetry::Delivery::Sender, sender
  end

  def test_development_ignores_the_monitor_url
    sender = destination({ "BOTO_MONITOR_URL" => URL, "BOTO_MONITOR_TOKEN" => TOKEN }, env_name: "development").build

    assert_kind_of Boto::Telemetry::Delivery::LocalSender, sender
  end

  def test_the_panel_address_is_read_only_in_development
    env = { "BOTO_DEVELOPMENT_PANEL" => URL }

    assert_kind_of Boto::Telemetry::Delivery::Sender, destination(env, env_name: "development").build
    assert_nil destination(env, env_name: "production").build
  end

  def test_development_sends_every_two_seconds_and_a_url_every_ten
    assert_equal 2, destination(env_name: "development").build.interval
    assert_equal 10, destination({ "BOTO_MONITOR_URL" => URL, "BOTO_MONITOR_TOKEN" => TOKEN }).build.interval
  end

  def test_without_url_or_development_nothing_is_collected_for_delivery
    assert_nil destination.build
  end

  def test_a_url_without_token_fails_at_boot
    error = assert_raises(ArgumentError) { destination({ "BOTO_MONITOR_URL" => URL }) }

    assert_includes error.message, "BOTO_MONITOR_TOKEN is required"
  end

  def test_an_empty_token_fails_like_a_missing_one
    assert_raises(ArgumentError) { destination({ "BOTO_MONITOR_URL" => URL, "BOTO_MONITOR_TOKEN" => "" }) }
  end

  def test_an_interval_that_is_not_a_number_fails_at_boot
    error = assert_raises(ArgumentError) { destination({ "BOTO_MONITOR_INTERVAL" => "often" }) }

    assert_includes error.message, "BOTO_MONITOR_INTERVAL must be a number"
  end

  def test_a_nil_env_is_read_as_empty
    assert_nil Boto::Telemetry::Delivery::Destination.new(env: nil, env_name: "production").build
  end
end
