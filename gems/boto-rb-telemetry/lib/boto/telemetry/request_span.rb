# frozen_string_literal: true

module Boto
  module Telemetry
    # The server span of one request. It is named after the route once the app has matched one,
    # and it records the status and the error that the app left in the Rack env.
    class RequestSpan
      ROUTE_KEY = "boto.route"
      ERROR_KEY = "boto.error"
      METHOD_KEY = "REQUEST_METHOD"
      PATH_KEY = "PATH_INFO"
      QUERY_KEY = "QUERY_STRING"
      HTTP_METHOD = "http.request.method"
      HTTP_ROUTE = "http.route"
      HTTP_STATUS = "http.response.status_code"
      URL_PATH = "url.path"
      URL_QUERY = "url.query"
      PROJECT_ATTRIBUTE = "boto.project"
      SERVER_ERROR = 500
      KIND = :server
      NO_IDS = { trace_id: nil, span_id: nil }.freeze

      def initialize(filter:, project:)
        @filter = filter
        @project = project
      end

      def start(env, tracer)
        parent = OpenTelemetry.propagation.extract(env, getter: OpenTelemetry::Common::Propagation.rack_env_getter)
        tracer.start_span(env[METHOD_KEY], with_parent: parent, kind: KIND, attributes: attributes(env))
      end

      def record(span, env, status)
        route = env[ROUTE_KEY]
        name_after_route(span, env[METHOD_KEY], route) if route
        span.set_attribute(HTTP_STATUS, status)
        record_error(span, env[ERROR_KEY], status)
      end

      # Hex ids for the log line; nil when the span is not recording (no SDK configured).
      def ids(span)
        context = span.context
        return NO_IDS unless context.valid?

        { trace_id: context.hex_trace_id, span_id: context.hex_span_id }
      end

      private

      def attributes(env)
        query = @filter.query(env[QUERY_KEY])
        attributes = { HTTP_METHOD => env[METHOD_KEY], URL_PATH => env[PATH_KEY], PROJECT_ATTRIBUTE => @project }
        attributes[URL_QUERY] = query unless query.to_s.empty?
        attributes
      end

      def name_after_route(span, method, route)
        span.name = "#{method} #{route}"
        span.set_attribute(HTTP_ROUTE, route)
      end

      # The exception is recorded as an event; the status carries only its class, not its message.
      def record_error(span, error, status)
        if error
          span.record_exception(error)
          span.status = OpenTelemetry::Trace::Status.error(error.class.name)
        elsif status >= SERVER_ERROR
          span.status = OpenTelemetry::Trace::Status.error
        end
      end
    end
  end
end
