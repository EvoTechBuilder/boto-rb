# frozen_string_literal: true

require "test_helper"

class OtlpTest < Minitest::Test
  COLLECTOR = "http://collector:4318"
  TRACES = "http://collector:4318/v1/traces"
  METRICS = "http://collector:4318/v1/metrics"
  ENDPOINT = "OTEL_EXPORTER_OTLP_ENDPOINT"
  INTERVAL = "OTEL_METRIC_EXPORT_INTERVAL"

  def test_adds_the_traces_path_to_a_base_endpoint
    assert_equal TRACES, Boto::Telemetry::Otlp.traces_url(COLLECTOR)
  end

  def test_does_not_double_the_slash_or_the_path
    assert_equal TRACES, Boto::Telemetry::Otlp.traces_url("#{COLLECTOR}/")
    assert_equal TRACES, Boto::Telemetry::Otlp.traces_url(TRACES)
  end

  def test_metrics_url_adds_the_metrics_path_without_doubling_it
    assert_equal METRICS, Boto::Telemetry::Otlp.metrics_url(COLLECTOR)
    assert_equal METRICS, Boto::Telemetry::Otlp.metrics_url("#{COLLECTOR}/")
    assert_equal METRICS, Boto::Telemetry::Otlp.metrics_url(METRICS)
  end

  def test_no_endpoint_means_no_span_processor
    assert_nil Boto::Telemetry::Otlp.span_processor({})
    assert_nil Boto::Telemetry::Otlp.span_processor(ENDPOINT => "")
  end

  def test_endpoint_builds_a_batch_span_processor
    processor = Boto::Telemetry::Otlp.span_processor(ENDPOINT => COLLECTOR)

    assert_kind_of OpenTelemetry::SDK::Trace::Export::BatchSpanProcessor, processor
    processor.shutdown
  end

  def test_no_endpoint_means_no_metric_reader
    assert_nil Boto::Telemetry::Otlp.metric_reader({})
    assert_nil Boto::Telemetry::Otlp.metric_reader(ENDPOINT => "")
  end

  def test_endpoint_builds_a_periodic_metric_reader
    reader = Boto::Telemetry::Otlp.metric_reader(ENDPOINT => COLLECTOR)

    assert_kind_of OpenTelemetry::SDK::Metrics::Export::PeriodicMetricReader, reader
    # Nothing was recorded, so the shutdown has nothing to send and opens no connection.
    assert_equal OpenTelemetry::SDK::Metrics::Export::SUCCESS, reader.shutdown
  end

  def test_export_interval_defaults_to_one_minute
    assert_equal 60_000, Boto::Telemetry::Otlp.export_interval({})
  end

  def test_export_interval_reads_milliseconds_from_the_environment
    assert_equal 5_000, Boto::Telemetry::Otlp.export_interval(INTERVAL => "5000")
  end

  def test_invalid_export_interval_names_the_variable
    error = assert_raises(ArgumentError) { Boto::Telemetry::Otlp.export_interval(INTERVAL => "soon") }
    assert_includes error.message, INTERVAL

    assert_raises(ArgumentError) { Boto::Telemetry::Otlp.export_interval(INTERVAL => "0") }
  end
end
