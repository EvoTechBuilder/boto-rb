# frozen_string_literal: true

require "test_helper"

class OtlpTest < Minitest::Test
  COLLECTOR = "http://collector:4318"
  TRACES = "http://collector:4318/v1/traces"

  def test_adds_the_traces_path_to_a_base_endpoint
    assert_equal TRACES, Boto::Telemetry::Otlp.traces_url(COLLECTOR)
  end

  def test_does_not_double_the_slash_or_the_path
    assert_equal TRACES, Boto::Telemetry::Otlp.traces_url("#{COLLECTOR}/")
    assert_equal TRACES, Boto::Telemetry::Otlp.traces_url(TRACES)
  end

  def test_no_endpoint_means_no_span_processor
    assert_nil Boto::Telemetry::Otlp.span_processor({})
    assert_nil Boto::Telemetry::Otlp.span_processor("OTEL_EXPORTER_OTLP_ENDPOINT" => "")
  end

  def test_endpoint_builds_a_batch_span_processor
    processor = Boto::Telemetry::Otlp.span_processor("OTEL_EXPORTER_OTLP_ENDPOINT" => COLLECTOR)

    assert_kind_of OpenTelemetry::SDK::Trace::Export::BatchSpanProcessor, processor
    processor.shutdown
  end
end
