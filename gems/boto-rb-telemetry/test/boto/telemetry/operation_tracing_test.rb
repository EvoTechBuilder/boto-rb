# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"

module TelemetryOps
  STORED = Boto::Operation::Result.success(:stored)

  Create = Class.new(Boto::Operation) { def call = success(:created) }
  Missing = Class.new(Boto::Operation) { def call = failure(:not_found) }
  Explodes = Class.new(Boto::Operation) { def call = raise("boom") }
  Stored = Class.new(Boto::Operation) { def call = STORED }
end

class OperationTracingTest < Minitest::Test
  ERROR = OpenTelemetry::Trace::Status::ERROR
  EXPORT = OpenTelemetry::SDK::Trace::Export
  REQUEST_NAME = "GET"
  OPERATION_NAME = "TelemetryOps::Create"

  def setup
    OtelGlobals.reset
    @exporter = EXPORT::InMemorySpanExporter.new
    @plugin = Boto::Plugins::Telemetry.new(
      env_name: "production", project_dir: "/apps/pedidos", env: Boto::Env.new({}),
      span_processor: EXPORT::SimpleSpanProcessor.new(@exporter), output: StringIO.new
    )
    @plugin.start
  end

  def teardown
    @plugin.stop
    OtelGlobals.reset
  end

  def request(app)
    @plugin.call(Rack::MockRequest.env_for("/orders", method: "GET"), app)
  end

  def run_operation(klass)
    request(lambda { |_env|
      result = klass.call
      [200, {}, [result.inspect]]
    })
  end

  def span_named(name)
    @exporter.finished_spans.find { |span| span.name == name }
  end

  def test_operation_span_is_child_of_the_request_span
    run_operation(TelemetryOps::Create)

    operation = span_named(OPERATION_NAME)
    request_span = span_named(REQUEST_NAME)
    assert_equal :internal, operation.kind
    assert_equal request_span.span_id, operation.parent_span_id
    assert_equal "success", operation.attributes["boto.operation.result"]
  end

  def test_failure_records_the_code
    run_operation(TelemetryOps::Missing)

    operation = span_named("TelemetryOps::Missing")
    assert_equal "failure", operation.attributes["boto.operation.result"]
    assert_equal "not_found", operation.attributes["boto.operation.failure"]
  end

  def test_exception_propagates_and_marks_the_span
    assert_raises(RuntimeError) { run_operation(TelemetryOps::Explodes) }

    operation = span_named("TelemetryOps::Explodes")
    assert_equal ERROR, operation.status.code
    assert_equal ["exception"], operation.events.map(&:name)
  end

  def test_returns_the_same_result_object
    returned = nil
    request(lambda { |_env|
      returned = TelemetryOps::Stored.call
      [200, {}, []]
    })

    assert_same TelemetryOps::STORED, returned
  end

  def test_anonymous_operation_uses_the_base_name
    anonymous = Class.new(Boto::Operation) { def call = success }
    run_operation(anonymous)

    assert span_named(Boto::Telemetry::OperationTracing::ANONYMOUS_NAME)
  end

  def test_install_twice_prepends_once
    Boto::Telemetry::OperationTracing.install
    Boto::Telemetry::OperationTracing.install

    assert_equal 1, Boto::Operation.singleton_class.ancestors.count(Boto::Telemetry::OperationTracing)
  end
end

module DurationOps
  Create = Class.new(Boto::Operation) { def call = success(:created) }
  Missing = Class.new(Boto::Operation) { def call = failure(:not_found) }
  Explodes = Class.new(Boto::Operation) { def call = raise("boom") }
end

module UnboundOps
  Create = Class.new(Boto::Operation) { def call = success }
end

class OperationDurationTest < Minitest::Test
  DURATION = "boto.operation.duration"
  EXPORT = OpenTelemetry::SDK::Trace::Export

  def setup
    OtelGlobals.reset
    @sink = MetricsSink.new
    @plugin = Boto::Plugins::Telemetry.new(
      env_name: "production", project_dir: "/apps/pedidos", env: Boto::Env.new({}),
      span_processor: EXPORT::SimpleSpanProcessor.new(EXPORT::InMemorySpanExporter.new),
      output: StringIO.new, metric_reader: @sink
    )
    @plugin.start
    DurationOps.extend(Boto::ProjectApp::Namespace)
    DurationOps.bind_app(Boto::ProjectContext.new(name: "pedidos", env_name: "production", env: Boto::Env.new({})))
  end

  def teardown
    @plugin.stop
    DurationOps.bind_app(nil)
    OtelGlobals.reset
  end

  def attributes = @sink.points(DURATION).first.attributes

  def test_records_the_name_result_and_project
    DurationOps::Create.call

    assert_equal 1, @sink.points(DURATION).first.count
    assert_equal({ "boto.operation" => "DurationOps::Create", "boto.operation.result" => "success",
                   "boto.project" => "pedidos" }, attributes)
  end

  def test_failure_result_is_recorded
    DurationOps::Missing.call

    assert_equal "failure", attributes["boto.operation.result"]
  end

  def test_exception_is_recorded_as_error_and_propagates
    assert_raises(RuntimeError) { DurationOps::Explodes.call }

    assert_equal "error", attributes["boto.operation.result"]
  end

  def test_operation_outside_a_booted_project_has_no_project
    UnboundOps::Create.call

    refute attributes.key?("boto.project")
  end

  def test_metrics_off_records_no_duration
    Boto::Telemetry::OperationTracing.install(metrics: false)
    DurationOps::Create.call

    assert_empty @sink.points(DURATION)
  end
end
