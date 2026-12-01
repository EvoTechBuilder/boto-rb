# frozen_string_literal: true

module Boto
  module Telemetry
    # Wraps each Boto::Operation.call in an internal span, child of the request span, and records its duration.
    # Operations are called with `.call` on the class, so it is prepended to the singleton class; the core does
    # not depend on OpenTelemetry. Helpers are module methods, so an operation's own class methods cannot shadow them.
    module OperationTracing
      SPAN_KIND = :internal
      ANONYMOUS_NAME = "Boto::Operation"
      DURATION_NAME = "boto.operation.duration"
      OPERATION_KEY = "boto.operation"
      PROJECT_KEY = "boto.project"
      RESULT_KEY = "boto.operation.result"
      FAILURE_KEY = "boto.operation.failure"
      SUCCESS = "success"
      FAILURE = "failure"
      ERROR = "error"
      CLOCK = Process::CLOCK_MONOTONIC

      # Idempotent: the plugin calls it on every start, and the histogram is created again each time, so it
      # belongs to the meter provider configured by then. Without metrics the duration is not recorded.
      def self.install(metrics: true, tracing: true)
        singleton = Boto::Operation.singleton_class
        singleton.prepend(self) unless singleton.include?(self)
        @duration = metrics ? create_duration : nil
        @attributes = {}
        # Looked up once: the provider's #tracer takes a lock and builds a key on every call.
        @tracer = tracing ? OpenTelemetry.tracer_provider.tracer(Boto::Plugins::Telemetry::TRACER_NAME) : nil
        @active = !@tracer.nil? || !@duration.nil?
      end

      # False when nothing is exported: the operation then runs without a span or a measurement.
      def self.active? = @active

      def self.trace(operation)
        started = clock
        result = tracer.in_span(span_name(operation), kind: SPAN_KIND) do |span|
          record(span, yield)
        end
        record_duration(operation, outcome(result), started)
        result
      rescue StandardError
        record_duration(operation, ERROR, started)
        raise
      end

      def self.span_name(operation) = operation.name || ANONYMOUS_NAME

      def self.record(span, result)
        if result.success?
          span.set_attribute(RESULT_KEY, SUCCESS)
        else
          span.set_attribute(RESULT_KEY, FAILURE)
          span.set_attribute(FAILURE_KEY, result.failure.code.to_s)
        end
        result
      end

      def self.outcome(result) = result.success? ? SUCCESS : FAILURE

      def self.record_duration(operation, outcome, started)
        return unless @duration

        @duration.record(clock - started, attributes: duration_attributes(operation, outcome))
      end

      # Built once per operation class and outcome: a call allocates no attribute hash.
      def self.duration_attributes(operation, outcome)
        by_outcome = (@attributes ||= {})[operation] ||= {}
        by_outcome[outcome] ||= begin
          attributes = { OPERATION_KEY => span_name(operation), RESULT_KEY => outcome }
          project = project_name(operation)
          attributes[PROJECT_KEY] = project if project
          attributes
        end
      end

      # nil when the operation's namespace is not a booted project (for example, in a console without it).
      def self.project_name(operation)
        operation.project_app.name
      rescue Boto::ProjectApp::NotBootedError
        nil
      end

      def self.create_duration
        OpenTelemetry.meter_provider.meter(RequestMetrics::METER_NAME)
                     .create_histogram(DURATION_NAME, unit: "s", description: "Duration of Boto operations.",
                                                      exemplar_reservoir: RequestMetrics.no_exemplars)
      end

      def self.tracer = @tracer || OpenTelemetry.tracer_provider.tracer(Boto::Plugins::Telemetry::TRACER_NAME)

      def self.clock = Process.clock_gettime(CLOCK)

      def call(...)
        return super unless OperationTracing.active?

        OperationTracing.trace(self) { super }
      end
    end
  end
end
