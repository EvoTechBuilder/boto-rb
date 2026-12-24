# frozen_string_literal: true

require "rack/utils"

module Boto
  # Builds an OpenAPI 3.1 document from an app's endpoints and schemas. Pure: it reads the
  # declarations and returns a Hash, without IO, so it runs at boot or from a CLI command.
  module OpenAPI
    SPEC_VERSION = "3.1.0"
    # OpenAPI 3.1 has no QUERY operation; 3.2.0 adds the Path Item `query` field.
    QUERY_SPEC_VERSION = "3.2.0"
    QUERY_VERB = "QUERY"
    JSON_CONTENT = "application/json"
    MULTIPART_CONTENT = "multipart/form-data"
    FORM_CONTENT = "application/x-www-form-urlencoded"
    PROBLEM_CONTENT = "application/problem+json"
    PROBLEM_SCHEMA_NAME = "Problem"
    PROBLEM_REF = { "$ref" => "#/components/schemas/#{PROBLEM_SCHEMA_NAME}" }.freeze
    PROBLEM_SCHEMA = {
      "type" => "object",
      "properties" => {
        "type" => { "type" => "string" },
        "title" => { "type" => "string" },
        "status" => { "type" => "integer" },
        "detail" => { "type" => "string" },
        "errors" => {
          "type" => "array",
          "items" => {
            "type" => "object",
            "properties" => { "param" => { "type" => "string" }, "message" => { "type" => "string" } }
          }
        }
      },
      "required" => %w[type title status]
    }.freeze

    PATH_PARAM = /:(\w+)/
    PATH_PARAM_TEMPLATE = '{\1}'
    NAMESPACE_SEPARATOR = "::"
    PATH_LOCATION = "path"
    QUERY_LOCATION = "query"
    COOKIE_LOCATION = "cookie"
    ARRAY_TYPE = "array"
    NO_CONTENT = 204
    BAD_REQUEST = 400
    NOT_FOUND = 404
    UNAUTHORIZED = 401
    FORBIDDEN = 403
    TOO_MANY_REQUESTS = 429
    PAYLOAD_TOO_LARGE = 413
    UNSUPPORTED_MEDIA_TYPE = 415
    UNPROCESSABLE = 422
    UPGRADE_REQUIRED = 426
    SERVICE_UNAVAILABLE = 503
    UNKNOWN_STATUS_TITLE = "Unknown Status"
    CAMEL_WORD_BOUNDARY = /([a-z\d])([A-Z])/
    CAMEL_ACRONYM_BOUNDARY = /([A-Z]+)([A-Z][a-z])/
    SNAKE_JOIN = '\1_\2'
    JSON_EXTENSION = ".json"

    # The name of an endpoint without its project namespace: Pedidos::Users::Show -> "UsersShow".
    def self.operation_id(endpoint)
      endpoint.name.split(NAMESPACE_SEPARATOR).drop(1).join
    end

    # api_version: the name of a version (:v2) to describe alone; nil for the complete document.
    def self.generate(app, title:, version:, description: nil, api_version: nil)
      scope = VersionScope.new(app, api_version)
      endpoints = scope.endpoints
      guards = endpoints.to_h { |endpoint| [endpoint, app.auth_for(endpoint)] }
      {
        "openapi" => spec_version(endpoints),
        "info" => info_object(title, scope.label || version, description),
        "paths" => paths(app, scope, guards),
        "components" => components(endpoints, guards)
      }
    end

    # The path of a version's document: /openapi.json -> /openapi/v2.json.
    def self.version_path(path, name)
      "#{path.delete_suffix(JSON_EXTENSION)}/#{name}#{JSON_EXTENSION}"
    end

    def self.paths(app, scope, guards)
      secured = guards.each_value.any?
      sorted = guards.keys.sort_by { |endpoint| scope.route_for(endpoint).reverse }
      sorted.each_with_object({}) do |endpoint, result|
        verb, path = scope.route_for(endpoint)
        key = openapi_path(path)
        operation = Operation.new(
          endpoint, auth: guards[endpoint], secured: secured, plugins: app.plugins_for(endpoint),
                    deprecated: app.api_version_for(endpoint)&.deprecated, form_files: app.form_files_for(endpoint)
        ).to_h
        (result[key] ||= {})[verb.downcase] = operation
      end
    end

    # The name of a strategy's security scheme: its class name in snake_case (Auth::ApiKey -> "api_key").
    # A named strategy of the project's :auth (authenticate :admin) is documented under its own name.
    def self.auth_scheme_name(auth)
      named = auth.scheme_name if auth.respond_to?(:scheme_name)
      named || scheme_name(auth.strategy)
    end

    def self.scheme_name(strategy)
      class_name = strategy.class.name.split(NAMESPACE_SEPARATOR).last
      class_name.gsub(CAMEL_ACRONYM_BOUNDARY, SNAKE_JOIN).gsub(CAMEL_WORD_BOUNDARY, SNAKE_JOIN).downcase
    end

    def self.components(endpoints, guards)
      components = { "schemas" => schemas(endpoints) }
      schemes = security_schemes(guards.values.compact)
      components["securitySchemes"] = schemes unless schemes.empty?
      components
    end

    def self.security_schemes(auths)
      auths.map { |auth| [auth_scheme_name(auth), auth.strategy.security_scheme] }
           .uniq.sort_by(&:first).to_h
    end

    def self.openapi_path(path)
      path.gsub(PATH_PARAM, PATH_PARAM_TEMPLATE)
    end

    def self.schemas(endpoints)
      roots = endpoints.flat_map do |endpoint|
        [endpoint.body_schema, endpoint.return_schema, *endpoint.event_schemas.values, *socket_schemas(endpoint)]
      end.compact
      named = SchemaCatalog.collect(roots).transform_values(&:json_schema)
      if named.key?(PROBLEM_SCHEMA_NAME)
        raise ArgumentError,
              "schema name #{PROBLEM_SCHEMA_NAME} is reserved for errors"
      end

      named.merge(PROBLEM_SCHEMA_NAME => PROBLEM_SCHEMA).sort_by(&:first).to_h
    end

    def self.socket_schemas(endpoint)
      endpoint.socket? ? Socket.schemas(endpoint.socket_contract) : []
    end

    def self.spec_version(endpoints)
      endpoints.any? { |endpoint| endpoint.route.first == QUERY_VERB } ? QUERY_SPEC_VERSION : SPEC_VERSION
    end

    # description is optional: omitted from the object when nil, not sent as null.
    def self.info_object(title, version, description)
      info = { "title" => title }
      info["description"] = description unless description.nil?
      info["version"] = version
      info
    end

    private_class_method :spec_version, :info_object
  end
end
