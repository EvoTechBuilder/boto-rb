# frozen_string_literal: true

module Boto
  module CLI
    module Frontend
      # One operation of client.ts: a method that calls the API with its params, body and response type.
      class TypeScriptOperation
        PATH_PARAM = /\{(\w+)\}/
        JSON_TYPE = "application/json"
        MULTIPART_TYPE = "multipart/form-data"
        SUCCESS_STATUS = /\A2/
        VOID = "void"
        BODY = "body"
        PATH_LOCATION = "path"
        QUERY_LOCATION = "query"
        # Cookies are not arguments: the browser sends them with the request (same-origin, as fetch does by default).
        INPUT_LOCATIONS = [PATH_LOCATION, QUERY_LOCATION].freeze
        INDENT = "    "
        EVENTS_EXTENSION = "x-boto-events"
        SOCKET_EXTENSION = "x-boto-socket"
        REDIRECT_EXTENSION = "x-boto-redirect"
        # A redirect answer comes back as data, not as the success body (see redirectTarget in the runtime).
        REDIRECT_TYPE = "{ redirect: string | null }"
        HANDLERS = "handlers"
        OPTIONS = "options?: SubscribeOptions"
        SOCKET_OPTIONS = "options?: SocketOptions"

        def initialize(types, verb, path, operation)
          @types = types
          @verb = verb
          @path = path
          @operation = operation
        end

        # The operationId in lowerCamelCase: UsersShow -> usersShow.
        def name
          operation_id.sub(/\A[A-Z]/, &:downcase)
        end

        # The operationId as the document has it: the key the server checks in operations.json.
        def operation_id
          @operation.fetch("operationId")
        end

        # A stream or a socket answers no JSON, so it gets subscribe or connect, not a request method.
        def source
          return socket_source if socket?
          return subscription_source if events?

          "#{INDENT}#{name}: (#{parameter_list}) =>\n#{INDENT}  request<#{return_type}>(#{call_arguments}),"
        end

        private

        # The argument object: path and query params, then the body. Empty for an operation with no input.
        def parameter_list
          return "" if inputs.empty?

          # With every input optional, the caller may omit the object: `users.index()`.
          default = inputs.none? { |_, _, required| required } ? " = {}" : ""
          "#{object_argument(inputs)}#{default}"
        end

        def object_argument(list)
          names = list.map(&:first).join(", ")
          fields = list.map { |field, type, required| "#{field}#{'?' unless required}: #{type}" }.join("; ")
          "{ #{names} }: { #{fields} }"
        end

        # Each input is [name, type, required].
        def inputs
          body_media ? parameter_inputs + [[BODY, @types.expression(body_media["schema"]), true]] : parameter_inputs
        end

        def parameter_inputs
          input_parameters.map { |param| [param["name"], @types.expression(param["schema"]), param["required"]] }
        end

        def call_arguments
          ["\"#{operation_id}\"", "\"#{@verb.upcase}\"", path_literal, *request_options].join(", ")
        end

        def path_literal
          "`#{path_template}`"
        end

        def path_template
          @path.gsub(PATH_PARAM) { "${encodeURIComponent(#{Regexp.last_match(1)})}" }
        end

        # Query params go in the query string; a multipart body goes as FormData, any other as JSON.
        def request_options
          options = []
          query = query_names
          options << "query: { #{query.join(', ')} }" if query.any?
          options << (multipart? ? "form: #{BODY}" : BODY) if body_media
          options << "redirect: true" if redirect?
          options.empty? ? [] : ["{ #{options.join(', ')} }"]
        end

        # A success response without a schema (204, or no returns) gives void.
        def return_type
          type = success_type
          redirect? ? "#{type} | #{REDIRECT_TYPE}" : type
        end

        def success_type
          schema = success_schema
          return VOID if schema.nil? || schema.empty?

          @types.expression(schema)
        end

        def success_schema
          _status, response = @operation.fetch("responses").find { |status, _| SUCCESS_STATUS.match?(status) }
          response&.dig("content", JSON_TYPE, "schema")
        end

        def query_names
          parameters.select { |param| param["in"] == QUERY_LOCATION }.map { |param| param["name"] }
        end

        def events?
          @operation.key?(EVENTS_EXTENSION)
        end

        def socket? = @operation.key?(SOCKET_EXTENSION)

        def redirect? = @operation.key?(REDIRECT_EXTENSION)

        # nome: { subscribe(params, handlers, options?) }: the params are the path and query ones, never the body.
        def subscription_source
          arguments = [*connection_params, "#{HANDLERS}: #{handlers_type(@operation[EVENTS_EXTENSION])}", OPTIONS]
          "#{INDENT}#{name}: {\n#{INDENT}  subscribe: (#{arguments.join(', ')}): Subscription =>\n" \
            "#{INDENT}    openEventStream(#{stream_request}, #{HANDLERS} as EventHandlers, options),\n#{INDENT}},"
        end

        # nome: { connect(params, handlers, options?) }: handlers take what the server sends.
        def socket_source
          socket = @operation[SOCKET_EXTENSION]
          arguments = [*connection_params, "#{HANDLERS}: #{handlers_type(socket['sends'])}", SOCKET_OPTIONS]
          "#{INDENT}#{name}: {\n#{INDENT}  connect: (#{arguments.join(', ')}): #{socket_type(socket)} =>\n" \
            "#{INDENT}    openSocket(#{stream_request}, #{HANDLERS} as SocketHandlers, options) " \
            "as #{socket_type(socket)},\n" \
            "#{INDENT}},"
        end

        # The path and query params as one argument object, empty when the operation has none.
        def connection_params
          parameter_inputs.empty? ? [] : [object_argument(parameter_inputs)]
        end

        # One optional handler per event name, typed by the schema of that event; {} when there are none.
        def handlers_type(events)
          fields = events.map do |event, schema|
            "#{@types.property_name(event)}?: (data: #{@types.expression(schema)}) => void"
          end
          fields.empty? ? "{}" : "{ #{fields.join('; ')} }"
        end

        # TypedSocket maps each event the client may send to the schema of its data (sockets.ts).
        def socket_type(socket)
          events = socket["receives"].map do |event, schema|
            "#{@types.property_name(event)}: #{@types.expression(schema)}"
          end
          "TypedSocket<{ #{events.join('; ')} }>"
        end

        def stream_request
          "{ url: #{stream_url}, headers: () => resolveHeaders(headers), op: \"#{operation_id}\", ref }"
        end

        def stream_url
          query = query_names
          suffix = query.empty? ? "" : "${queryString({ #{query.join(', ')} })}"
          "`${baseUrl}#{path_template}#{suffix}`"
        end

        def parameters
          @operation.fetch("parameters", [])
        end

        def input_parameters = parameters.select { INPUT_LOCATIONS.include?(it["in"]) }

        def body_media
          @operation.dig("requestBody", "content")&.values&.first
        end

        def multipart?
          @operation.dig("requestBody", "content")&.key?(MULTIPART_TYPE)
        end
      end
    end
  end
end
