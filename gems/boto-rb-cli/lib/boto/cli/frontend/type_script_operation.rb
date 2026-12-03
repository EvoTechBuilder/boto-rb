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
        QUERY_LOCATION = "query"
        INDENT = "    "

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

        def source
          "#{INDENT}#{name}: (#{parameter_list}) =>\n#{INDENT}  request<#{return_type}>(#{call_arguments}),"
        end

        private

        # The argument object: path and query params, then the body. Empty for an operation with no input.
        def parameter_list
          return "" if inputs.empty?

          names = inputs.map(&:first).join(", ")
          fields = inputs.map { |field, type, required| "#{field}#{'?' unless required}: #{type}" }.join("; ")
          # With every input optional, the caller may omit the object: `users.index()`.
          default = inputs.none? { |_, _, required| required } ? " = {}" : ""
          "{ #{names} }: { #{fields} }#{default}"
        end

        # Each input is [name, type, required].
        def inputs
          params = parameters.map { |param| [param["name"], @types.expression(param["schema"]), param["required"]] }
          body_media ? params + [[BODY, @types.expression(body_media["schema"]), true]] : params
        end

        def call_arguments
          ["\"#{operation_id}\"", "\"#{@verb.upcase}\"", path_literal, *request_options].join(", ")
        end

        def path_literal
          "`#{@path.gsub(PATH_PARAM) { "${encodeURIComponent(#{Regexp.last_match(1)})}" }}`"
        end

        # Query params go in the query string; a multipart body goes as FormData, any other as JSON.
        def request_options
          options = []
          query = parameters.select { |param| param["in"] == QUERY_LOCATION }.map { |param| param["name"] }
          options << "query: { #{query.join(', ')} }" if query.any?
          options << (multipart? ? "form: #{BODY}" : BODY) if body_media
          options.empty? ? [] : ["{ #{options.join(', ')} }"]
        end

        # A success response without a schema (204, or no returns) gives void.
        def return_type
          schema = success_schema
          return VOID if schema.nil? || schema.empty?

          @types.expression(schema)
        end

        def success_schema
          _status, response = @operation.fetch("responses").find { |status, _| SUCCESS_STATUS.match?(status) }
          response&.dig("content", JSON_TYPE, "schema")
        end

        def parameters
          @operation.fetch("parameters", [])
        end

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
