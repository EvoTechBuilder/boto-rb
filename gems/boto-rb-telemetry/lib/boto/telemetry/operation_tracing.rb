# frozen_string_literal: true

module Boto
  module Telemetry
    # Wraps each Boto::Operation.call in an internal span, child of the request span. Operations are
    # called with `.call` on the class, so it is prepended to the singleton class; the core does not
    # depend on OpenTelemetry. Helpers are module methods, so an operation's own class methods cannot shadow them.
    module OperationTracing
      SPAN_KIND = :internal
      ANONYMOUS_NAME = "Boto::Operation"
      RESULT_KEY = "boto.operation.result"
      FAILURE_KEY = "boto.operation.failure"
      SUCCESS = "success"
      FAILURE = "failure"

      # Idempotent: the plugin calls it on every start.
      def self.install
        singleton = Boto::Operation.singleton_class
        singleton.prepend(self) unless singleton.include?(self)
      end

      def self.trace(operation)
        tracer.in_span(span_name(operation), kind: SPAN_KIND) do |span|
          record(span, yield)
        end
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

      def self.tracer = OpenTelemetry.tracer_provider.tracer(Boto::Plugins::Telemetry::TRACER_NAME)

      def call(...)
        OperationTracing.trace(self) { super }
      end
    end
  end
end
