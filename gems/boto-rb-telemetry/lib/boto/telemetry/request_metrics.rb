# frozen_string_literal: true

module Boto
  module Telemetry
    # The HTTP server metrics of one project: the requests in flight and how long each one took.
    # Built after the SDK is configured; without it the instruments are the API's no-op ones.
    # The attribute hashes are built once per method, route and status and reused, so a request allocates none.
    class RequestMetrics
      DURATION_NAME = "http.server.request.duration"
      ACTIVE_NAME = "http.server.active_requests"
      METER_NAME = "boto"
      ERROR_TYPE = "error.type"
      STATUS_INDEX = 0
      CLOCK = Process::CLOCK_MONOTONIC
      # The semantic convention names unknown methods _OTHER, which also bounds the cached attribute sets.
      KNOWN_METHODS = %w[GET HEAD POST PUT PATCH DELETE OPTIONS QUERY TRACE CONNECT].freeze
      OTHER_METHOD = "_OTHER"

      # Exemplars read the clock and the context on every record; Boto does not export them.
      def self.no_exemplars = OpenTelemetry::SDK::Metrics::Exemplar::NoopExemplarReservoir.new

      def initialize(project:, meter_provider: OpenTelemetry.meter_provider)
        meter = meter_provider.meter(METER_NAME)
        @project = project
        @duration = meter.create_histogram(DURATION_NAME, unit: "s", description: "Duration of HTTP server requests.",
                                                          exemplar_reservoir: self.class.no_exemplars)
        @active = meter.create_up_down_counter(ACTIVE_NAME, unit: "{request}", description: "HTTP server requests in flight.",
                                                            exemplar_reservoir: self.class.no_exemplars)
        @base = {}
        @by_route = {}
      end

      def started(env)
        @active.add(1, attributes: base_attributes(env[RequestSpan::METHOD_KEY]))
      end

      def finished(env, status, duration, error = nil)
        method = env[RequestSpan::METHOD_KEY]
        @active.add(-1, attributes: base_attributes(method))
        @duration.record(duration, attributes: duration_attributes(env, method, status, error))
      end

      # Counts the request while the block runs and records it when the block ends, also when it raises.
      def track(env)
        started_at = clock
        started(env)
        status = RequestSpan::SERVER_ERROR
        error = nil
        begin
          response = yield
          status = response[STATUS_INDEX]
          response
        rescue StandardError => error
          raise
        ensure
          finished(env, status, clock - started_at, error)
        end
      end

      private

      def base_attributes(method)
        method = OTHER_METHOD unless KNOWN_METHODS.include?(method)
        @base[method] ||= { RequestSpan::HTTP_METHOD => method, RequestSpan::PROJECT_ATTRIBUTE => @project }
      end

      def duration_attributes(env, method, status, error)
        type = error_type(env, status, error)
        return with_error(env, method, status, type) if type

        method = OTHER_METHOD unless KNOWN_METHODS.include?(method)
        route = env[RequestSpan::ROUTE_KEY]
        by_status = (@by_route[method] ||= {})[route] ||= {}
        by_status[status] ||= build_attributes(method, route, status)
      end

      # Errors are rare and their type is open-ended, so these attributes are not cached.
      def with_error(env, method, status, type)
        build_attributes(method, env[RequestSpan::ROUTE_KEY], status).merge(ERROR_TYPE => type)
      end

      def build_attributes(method, route, status)
        attributes = base_attributes(method).merge(RequestSpan::HTTP_STATUS => status)
        attributes[RequestSpan::HTTP_ROUTE] = route if route
        attributes
      end

      # The exception class when there is one; a 5xx without exception is named by its status.
      def error_type(env, status, error)
        failure = error || env[RequestSpan::ERROR_KEY]
        return failure.class.name if failure

        status.to_s if status >= RequestSpan::SERVER_ERROR
      end

      def clock = Process.clock_gettime(CLOCK)
    end
  end
end
