# frozen_string_literal: true

require "test_helper"

class WebSettingsTest < Minitest::Test
  def test_default_snapshot_ttl_is_twelve_hours
    assert_equal 43_200, Boto::Web::Settings.new.snapshot_ttl
  end

  def test_from_reads_the_app_web_options
    config = Boto::Configuration.new(env_name: "production")
    config.web(snapshot_ttl: 60)

    assert_equal 60, Boto::Web::Settings.from(config).snapshot_ttl
  end

  def test_from_without_app_web_keeps_the_default
    config = Boto::Configuration.new(env_name: "production")

    assert_equal 43_200, Boto::Web::Settings.from(config).snapshot_ttl
  end

  def test_snapshot_ttl_must_be_a_positive_integer
    [0, -1, 1.5, "60", nil].each do |value|
      error = assert_raises(ArgumentError) { Boto::Web::Settings.new(snapshot_ttl: value) }
      assert_equal "web: snapshot_ttl must be a positive Integer (seconds)", error.message
    end
  end

  def test_transport_is_http_by_default_and_when_given
    assert_equal :http, Boto::Web::Settings.new.transport
    assert_equal :http, Boto::Web::Settings.new(transport: :http).transport
  end

  def test_transport_other_than_http_is_refused
    [:websocket, "http", nil].each do |value|
      error = assert_raises(ArgumentError) { Boto::Web::Settings.new(transport: value) }
      assert_equal "web: transport must be one of :http", error.message
    end
  end

  def test_unknown_option_is_an_error
    assert_raises(ArgumentError) { Boto::Web::Settings.new(ttl: 60) }
  end
end
