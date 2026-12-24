# frozen_string_literal: true

module Boto
  module OpenAPI
    # The operation object of one endpoint: its parameters, body and responses.
    class Operation
      REDIRECT_EXTENSION = "x-boto-redirect"
      SEE_OTHER = 303
      LOCATION_HEADER = "Location"
      LOCATION_DESCRIPTION = "Where the client goes: the path given to redirect_to."

      # auth: the :auth plugin guarding the endpoint, or nil. secured: whether the document declares any security.
      # plugins: every plugin that runs on the endpoint, each one declaring the errors it can answer.
      # deprecated: the endpoint's API version is deprecated. form_files: [key, patterns, list?] per file field, or nil.
      def initialize(endpoint, auth: nil, secured: false, plugins: [], deprecated: false, form_files: nil)
        @endpoint = endpoint
        @auth = auth
        @secured = secured
        @plugins = plugins
        @deprecated = deprecated
        @form_files = form_files
      end

      def to_h
        operation = { "operationId" => OpenAPI.operation_id(@endpoint) }
        operation["summary"] = @endpoint.summary_text if @endpoint.summary_text
        operation["deprecated"] = true if @deprecated
        params = parameters
        operation["parameters"] = params unless params.empty?
        operation["requestBody"] = request_body if @endpoint.body_schema
        operation["security"] = security if @secured
        operation["responses"] = responses
        operation[EventStream::EXTENSION] = EventStream.refs(@endpoint.event_schemas) if @endpoint.events?
        operation[Socket::EXTENSION] = Socket.extension(@endpoint.socket_contract) if @endpoint.socket?
        operation[Cookies::EXTENSION] = true if @endpoint.cookies?
        operation[REDIRECT_EXTENSION] = true if @endpoint.redirects?
        operation
      end

      private

      # Empty list = public: the document has no global security, so each operation states its own.
      def security
        return [] unless @auth

        [{ OpenAPI.auth_scheme_name(@auth) => [] }]
      end

      def definitions
        @endpoint.params.definitions
      end

      def parameters
        definitions.map { |definition| parameter(definition) } + Cookies.parameters(@endpoint.read_cookies)
      end

      def parameter(definition)
        path = path_param_names.include?(definition.name)
        {
          "name" => definition.key,
          "in" => path ? PATH_LOCATION : QUERY_LOCATION,
          "required" => path || definition.required,
          "schema" => parameter_schema(definition)
        }
      end

      def parameter_schema(definition)
        schema = definition.type.json_schema
        return schema if definition.default.equal?(Params::MISSING)

        schema.merge("default" => definition.default)
      end

      def request_body
        { "required" => true, "content" => request_content }
      end

      # form: true accepts the same schema as JSON and as an HTML form, so both types share one media object.
      def request_content
        media = media_object
        return { content_type => media } unless @endpoint.form_body?

        { JSON_CONTENT => media, FORM_CONTENT => media }
      end

      def content_type = @form_files ? MULTIPART_CONTENT : JSON_CONTENT

      def media_object
        media = { "schema" => @endpoint.body_schema.json_schema_ref }
        media["encoding"] = encoding if @form_files
        media
      end

      # The content type each file field accepts, so the Swagger UI and Scalar offer a file picker.
      def encoding
        @form_files.to_h { |key, patterns, _list| [key, { "contentType" => patterns.join(", ") }] }
      end

      def responses
        result = { status.to_s => success_response }
        result[SEE_OTHER.to_s] = redirect_response if @endpoint.redirects?
        error_codes.each { |code| result[code.to_s] = problem_response(code) }
        result
      end

      def redirect_response
        location = { "description" => LOCATION_DESCRIPTION, "schema" => { "type" => "string" } }
        { "description" => title_for(SEE_OTHER), "headers" => { LOCATION_HEADER => location } }
      end

      def status
        return Socket::STATUS if @endpoint.socket?

        @endpoint.events? ? EventStream::STATUS : @endpoint.default_status
      end

      def success_response
        response = base_success_response
        return response if @endpoint.written_cookies.empty?

        response.merge("headers" => Cookies.headers(@endpoint.written_cookies))
      end

      def base_success_response
        return EventStream.response(@endpoint.event_schemas) if @endpoint.events?
        return Socket.response if @endpoint.socket?

        response = { "description" => title_for(status) }
        return response if status == NO_CONTENT

        response.merge("content" => { JSON_CONTENT => { "schema" => response_schema } })
      end

      def response_schema
        schema = @endpoint.return_schema
        return {} unless schema

        ref = schema.json_schema_ref
        @endpoint.returns_list? ? { "type" => ARRAY_TYPE, "items" => ref } : ref
      end

      def error_codes
        (@endpoint.error_statuses + implicit_error_codes + plugin_error_statuses).uniq.sort
      end

      def plugin_error_statuses
        @plugins.flat_map(&:error_statuses)
      end

      def implicit_error_codes
        [
          (UNPROCESSABLE if validated?), (NOT_FOUND unless path_param_names.empty?),
          (UNAUTHORIZED if @auth), (FORBIDDEN if @endpoint.authorization),
          (TOO_MANY_REQUESTS if @endpoint.rate_limit_rule),
          (UNSUPPORTED_MEDIA_TYPE if @form_files), *body_error_codes, *stream_error_codes
        ].compact
      end

      def stream_error_codes
        return EventStream::ERROR_CODES if @endpoint.events?

        @endpoint.socket? ? Socket::ERROR_CODES : []
      end

      def body_error_codes
        reads_input? ? [BAD_REQUEST, PAYLOAD_TOO_LARGE] : []
      end

      # The core reads the body when the endpoint declares one, or when it takes params outside the path.
      def reads_input?
        !@endpoint.body_schema.nil? || !(@endpoint.params.names - path_param_names).empty?
      end

      def validated?
        !definitions.empty? || !@endpoint.body_schema.nil?
      end

      def path_param_names
        @endpoint.path_param_names
      end

      def problem_response(code)
        { "description" => title_for(code), "content" => { PROBLEM_CONTENT => { "schema" => PROBLEM_REF } } }
      end

      def title_for(code)
        Rack::Utils::HTTP_STATUS_CODES.fetch(code, UNKNOWN_STATUS_TITLE)
      end
    end
  end
end
