# frozen_string_literal: true

require "test_helper"

class SdkTest < Minitest::Test
  # Counts the shutdowns that the SDK's meter provider sends to its readers.
  class CountingReader < OpenTelemetry::SDK::Metrics::Export::MetricReader
    attr_reader :shutdowns

    def initialize
      super
      @shutdowns = 0
    end

    def shutdown(timeout: nil)
      @shutdowns += 1
      OpenTelemetry::SDK::Metrics::Export::SUCCESS
    end
  end

  def setup
    OtelGlobals.reset
    @sdk = Boto::Telemetry::Sdk.new
    @configured = 0
    @shutdowns = 0
  end

  def teardown
    OtelGlobals.reset
  end

  def configure
    @configured += 1
    true
  end

  def shutdown
    @shutdowns += 1
  end

  def test_configures_once_for_repeated_starts_of_a_pid
    2.times { @sdk.start(1) { configure } }

    assert_equal 1, @configured
  end

  def test_shuts_down_only_on_the_last_stop
    2.times { @sdk.start(1) { configure } }

    @sdk.stop(1) { shutdown }
    assert_equal 0, @shutdowns

    @sdk.stop(1) { shutdown }
    assert_equal 1, @shutdowns
  end

  def test_extra_stop_does_nothing
    @sdk.start(1) { configure }
    @sdk.stop(1) { shutdown }
    @sdk.stop(1) { shutdown }

    assert_equal 1, @shutdowns
  end

  def test_does_not_shut_down_when_nothing_was_configured
    @sdk.start(1) { false }
    @sdk.stop(1) { shutdown }

    assert_equal 0, @shutdowns
  end

  def test_keeps_trying_to_configure_until_one_start_does
    @sdk.start(1) { false }
    @sdk.start(1) { configure }
    @sdk.start(1) { configure }

    assert_equal 1, @configured
  end

  def test_a_forked_pid_configures_its_own_sdk_and_ignores_the_parent_count
    @sdk.start(1) { configure }
    @sdk.start(2) { configure }
    assert_equal 2, @configured

    @sdk.stop(1) { shutdown }
    assert_equal 0, @shutdowns

    @sdk.stop(2) { shutdown }
    assert_equal 1, @shutdowns
  end

  def test_last_stop_shuts_down_the_sdk_meter_provider
    reader = CountingReader.new
    @sdk.start(1) do
      provider = OpenTelemetry::SDK::Metrics::MeterProvider.new
      provider.add_metric_reader(reader)
      OpenTelemetry.meter_provider = provider
      true
    end

    @sdk.stop(1) { shutdown }

    assert_equal 1, reader.shutdowns
  end

  def test_stop_without_an_sdk_meter_provider_only_runs_the_block
    @sdk.start(1) { configure }
    @sdk.stop(1) { shutdown }

    assert_equal 1, @shutdowns
  end
end
