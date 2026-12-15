# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Renders an endpoint and its test. Path params take the type of their field; without one, id and *_id are
      # integers.
      class EndpointBlueprint < Blueprint
        KIND = "endpoint"
        DEFAULT_PARAM_TYPE = "string"
        INTEGER_PARAM_TYPE = "integer"
        UUID_PARAM_TYPE = "uuid"
        ID_PARAM = "id"
        INTEGER_PARAM = /\A(\w+_)?id\z/
        PARAM_PLACEHOLDER = "1"
        ROOT_PATH = "/"
        QUERY_VERB = "query"
        INPUT_VERBS = %w[post put patch query].freeze
        JSON_CONTENT_TYPE = "application/json"
        # The token the webapi test_helper puts in API_TOKENS.
        TEST_TOKEN = "test-token"
        # The call sits in a test method: its arguments go two levels in, and its closing parenthesis one level in.
        ARGUMENT_INDENT = " " * 6
        CLOSE_INDENT = " " * 4

        attr_reader :route

        # notices: messages about what was left out, printed with the summary.
        # id_type: the type of a bare :id param, uuid when the resource's model has uuid ids.
        def initialize(name:, namespace:, route:, fields:, body:, returns:, auth:, layout:, notices: [],
                       id_type: INTEGER_PARAM_TYPE)
          @namespace = namespace
          @route = route
          @auth = auth
          @body = body
          @returns = returns
          @notices = notices
          @id_type = id_type
          @api_version = EndpointConvention.api_version(name)
          super(KIND, name: name, fields: path_params(fields), namespace: namespace, layout: layout)
          @body_source = body && schema_constant(body)
          @returns_source = returns && returns_constant(returns)
        end

        def report = [*@notices, summary]

        def summary
          parts = ["endpoint #{route.verb.upcase} #{effective_path}"]
          parts << "body: #{@body}" if @body
          parts << "returns: #{@returns}" if @returns
          parts.join("  ")
        end

        private

        def path_params(fields)
          ensure_path_fields!(fields)
          route.param_names.map { |param| typed_param(param, fields) }
        end

        def typed_param(param, fields)
          field = fields.find { it.name == param } ||
                  FieldSpec.parse("#{param}:#{default_param_type(param)}", namespace: @namespace)
          return field if field.scalar?

          raise Error, %(path param "#{param}" must be a scalar type (#{FieldSpec::TYPES.keys.join(', ')}))
        end

        def default_param_type(param)
          return @id_type if param == ID_PARAM
          return INTEGER_PARAM_TYPE if INTEGER_PARAM.match?(param)

          DEFAULT_PARAM_TYPE
        end

        def ensure_path_fields!(fields)
          unknown = fields.find { !route.param_names.include?(it.name) }
          return unless unknown

          raise Error, %(field "#{unknown.name}" is not a path param of #{route.path})
        end

        def schema_constant(name)
          ConstantName.new(name, namespace: @namespace).with_suffix(FieldSpec::SCHEMA_SUFFIX).constant
        end

        def returns_constant(returns)
          match = FieldSpec::LIST.match(returns)
          return "[#{schema_constant(match[1])}]" if match

          schema_constant(returns)
        end

        def locals
          super.merge(
            verb: route.verb, path: route.path, params: fields, body_source: @body_source,
            returns_source: @returns_source, signature: signature, test_name: test_name,
            request_call: request_call, http_verb: route.verb.upcase
          )
        end

        def signature
          keywords = [*route.param_names.map { "#{it}:" }, *("body:" if @body_source)]
          keywords.empty? ? "" : "(#{keywords.join(', ')})"
        end

        def test_name
          slug = route.path.downcase.gsub(/[^a-z0-9]+/, "_").delete_prefix("_").delete_suffix("_")
          [route.verb, slug].reject(&:empty?).join("_")
        end

        # With options, one argument per line: the line of a call with auth and a body goes past 120 columns.
        def request_call
          verb_method, leading = route.verb == QUERY_VERB ? ["request", [%("QUERY")]] : [route.verb, []]
          args = [*leading, %("#{request_path}"), *request_options]
          return "Rack::MockRequest.new(APP).#{verb_method}(#{args.join(', ')})" if request_options.empty?

          arguments = args.map { "#{ARGUMENT_INDENT}#{it}" }.join(",\n")
          "Rack::MockRequest.new(APP).#{verb_method}(\n#{arguments}\n#{CLOSE_INDENT})"
        end

        def request_path = effective_path.gsub(/:\w+/, PARAM_PLACEHOLDER)

        # The path the app answers to: the declared route with the version folder mounted in front of it.
        def effective_path
          return route.path unless @api_version

          route.path == ROOT_PATH ? version_prefix : "#{version_prefix}#{route.path}"
        end

        def version_prefix = "/#{@api_version}"

        def request_options
          options = []
          options << %(input: "{}") if INPUT_VERBS.include?(route.verb)
          options << %("CONTENT_TYPE" => "#{JSON_CONTENT_TYPE}") if @body_source
          options << %("HTTP_AUTHORIZATION" => "Bearer #{TEST_TOKEN}") if @auth
          options
        end
      end
    end
  end
end
