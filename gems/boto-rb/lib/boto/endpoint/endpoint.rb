# frozen_string_literal: true

require "rack/request"

module Boto
  # Base class for one endpoint. Subclasses declare route, params and status at class level,
  # and implement #call with the already-extracted params as keyword arguments.
  class Endpoint
    include ProjectApp

    class RouteError < StandardError; end

    VERBS = %w[GET POST PUT PATCH DELETE QUERY].freeze
    DEFAULT_STATUS = 200
    STATUS_RANGE = (100..599)
    DYNAMIC_PREFIX = ":"
    ERROR_STATUS_RANGE = (400..599)
    NO_ERROR_STATUSES = [].freeze
    BODY_MESSAGE = "body must be a Boto::Schema subclass"
    RETURNS_MESSAGE = "returns must be a Boto::Schema subclass or [subclass]"
    SUMMARY_MESSAGE = "summary must be a non-empty String"
    PLUGIN_NAME = /\A[a-z][a-z0-9_]*\z/
    PRINCIPAL_KEY = "boto.principal"
    NO_SKIPS = [].freeze
    NO_MIDDLEWARES = [].freeze
    MIDDLEWARE_MESSAGE = "middleware %<klass>s is not a Boto::Middleware subclass"
    MIDDLEWARE_DUPLICATE_MESSAGE = "middleware %<klass>s already declared"
    AUTHORIZE_BLOCK_MESSAGE = "authorize needs a block"
    AUTHORIZE_DUPLICATE_MESSAGE = "authorize already declared"
    AUTHORIZE_SKIP_MESSAGE = "skip :auth conflicts with authorize"
    AUTHORIZE_UNKNOWN_MESSAGE = "authorize asks for unknown params: %<keys>s"
    KEYWORD_TYPES = %i[key keyreq].freeze
    # authorize_keys for a block with **rest: the guard passes every argument.
    ALL_KEYWORDS = :all
    RATE_LIMIT_DUPLICATE_MESSAGE = "rate_limit already declared"
    RATE_LIMIT_KEY_MESSAGE = "rate_limit key must be a Symbol or respond to call"
    RATE_LIMIT_UNKNOWN_MESSAGE = "rate_limit asks for unknown key: %<key>s"
    RateLimitRule = Data.define(:limit, :period, :key)

    class << self
      def get(path)
        define_route("GET", path)
      end

      def post(path)
        define_route("POST", path)
      end

      def put(path)
        define_route("PUT", path)
      end

      def patch(path)
        define_route("PATCH", path)
      end

      def delete(path)
        define_route("DELETE", path)
      end

      def query(path)
        define_route("QUERY", path)
      end

      def route
        @route
      end

      def path_param_names
        return [] unless route

        route.last.split("/").filter_map do |segment|
          segment.delete_prefix(DYNAMIC_PREFIX).to_sym if segment.start_with?(DYNAMIC_PREFIX)
        end
      end

      def param(name, type, **options)
        params.declare(name, type, **options)
      end

      def params
        @params ||= Boto::Params.new
      end

      def status(code)
        raise ArgumentError, "invalid status #{code.inspect}" unless valid_status?(code)

        @status = code
      end

      def default_status
        @status || DEFAULT_STATUS
      end

      def body(schema)
        raise ArgumentError, "body already declared" if @body_schema
        raise ArgumentError, BODY_MESSAGE unless schema_class?(schema)

        @body_schema = schema
      end

      attr_reader :body_schema

      def returns(schema)
        raise ArgumentError, "returns already declared" if @return_schema

        @return_schema = single_return_schema(schema)
        @returns_list = schema.is_a?(Array)
      end

      attr_reader :return_schema

      def returns_list?
        @returns_list == true
      end

      def summary(text)
        raise ArgumentError, SUMMARY_MESSAGE unless text.is_a?(String) && !text.strip.empty?

        @summary_text = text.dup.freeze
      end

      attr_reader :summary_text

      def errors(*statuses)
        statuses.each do |status|
          raise ArgumentError, "invalid error status #{status.inspect}" unless valid_error_status?(status)
        end
        @error_statuses = (error_statuses + statuses).uniq.sort.freeze
      end

      def error_statuses
        @error_statuses || NO_ERROR_STATUSES
      end

      def skip(*names)
        raise ArgumentError, "skip needs at least one plugin name" if names.empty?

        @skipped_plugins = (skipped_plugins + names.map { |name| plugin_name(name) }).uniq.freeze
      end

      def skipped_plugins
        @skipped_plugins || NO_SKIPS
      end

      def middleware(klass, **options)
        ensure_middleware_class!(klass)
        ensure_middleware_not_declared!(klass)

        @middlewares = (middlewares + [[klass, options.freeze]]).freeze
      end

      def middlewares
        @middlewares || NO_MIDDLEWARES
      end

      def authenticate(strategy, **options)
        raise ArgumentError, "authenticate already declared" if @authentication

        @authentication = [plugin_name(strategy), options.freeze].freeze
      end

      attr_reader :authentication

      # The block receives the principal first, then the keywords it declares (see authorize_keys).
      def authorize(&block)
        raise ArgumentError, AUTHORIZE_BLOCK_MESSAGE unless block
        raise ArgumentError, AUTHORIZE_DUPLICATE_MESSAGE if @authorization

        @authorization = block
      end

      attr_reader :authorization, :authorization_keys

      # key: a param or body field name (read per request), or a callable that receives the args.
      def rate_limit(limit:, period:, key:)
        raise ArgumentError, RATE_LIMIT_DUPLICATE_MESSAGE if @rate_limit_rule
        raise ArgumentError, RATE_LIMIT_KEY_MESSAGE unless key.is_a?(Symbol) || key.respond_to?(:call)

        @rate_limit_rule = RateLimitRule.new(limit:, period:, key:)
      end

      attr_reader :rate_limit_rule

      def compile!
        ensure_no_body_conflict!
        ensure_no_auth_skip_conflict!
        ensure_no_authorize_skip_conflict!
        compile_authorization_keys
        compile_rate_limit_key
        params.freeze
        body_schema&.compile!
        return_schema&.compile!
        self
      end

      private

      def single_return_schema(schema)
        candidate = schema.is_a?(Array) && schema.size == 1 ? schema.first : schema
        raise ArgumentError, RETURNS_MESSAGE unless schema_class?(candidate)

        candidate
      end

      def schema_class?(value)
        value.is_a?(Class) && value < Boto::Schema
      end

      def valid_error_status?(code)
        code.is_a?(Integer) && ERROR_STATUS_RANGE.cover?(code)
      end

      def ensure_no_body_conflict!
        return unless body_schema && params.names.include?(:body)

        raise ArgumentError, "param :body conflicts with the body schema"
      end

      def plugin_name(name)
        valid = (name.is_a?(String) || name.is_a?(Symbol)) && PLUGIN_NAME.match?(name.to_s)
        raise ArgumentError, "invalid plugin name #{name.inspect}" unless valid

        name.to_sym
      end

      def ensure_middleware_class!(klass)
        return if klass.is_a?(Class) && klass < Boto::Middleware

        raise ArgumentError, format(MIDDLEWARE_MESSAGE, klass: klass.inspect)
      end

      def ensure_middleware_not_declared!(klass)
        return unless middlewares.any? { |declared, _options| declared == klass }

        raise ArgumentError, format(MIDDLEWARE_DUPLICATE_MESSAGE, klass: klass.inspect)
      end

      def ensure_no_auth_skip_conflict!
        return unless authentication && skipped_plugins.include?(:auth)

        raise ArgumentError, "skip :auth conflicts with authenticate"
      end

      def ensure_no_authorize_skip_conflict!
        return unless @authorization && skipped_plugins.include?(:auth)

        raise ArgumentError, AUTHORIZE_SKIP_MESSAGE
      end

      def compile_authorization_keys
        return unless @authorization

        @authorization_keys = keyword_names(@authorization)
        ensure_known_authorization_keys!
      end

      # A typo in the block would otherwise answer 500 on every request.
      def ensure_known_authorization_keys!
        return if @authorization_keys == ALL_KEYWORDS

        known = params.names + (body_schema ? [:body] : [])
        unknown = @authorization_keys - known
        raise ArgumentError, format(AUTHORIZE_UNKNOWN_MESSAGE, keys: unknown.join(", ")) unless unknown.empty?
      end

      # Same reason as ensure_known_authorization_keys!: a typo would answer 500 on every request.
      def compile_rate_limit_key
        key = @rate_limit_rule&.key
        return unless key.is_a?(Symbol) && !rate_limit_key_known?(key)

        raise ArgumentError, format(RATE_LIMIT_UNKNOWN_MESSAGE, key: key)
      end

      def rate_limit_key_known?(key)
        params.names.include?(key) || body_schema&.fields&.any? { |field| field.name == key }
      end

      def keyword_names(block)
        return ALL_KEYWORDS if block.parameters.any? { |type, _name| type == :keyrest }

        block.parameters.filter_map { |type, name| name if KEYWORD_TYPES.include?(type) }.freeze
      end

      def define_route(verb, path)
        raise RouteError, "route already defined: #{route.join(" ")}" if route
        raise ArgumentError, "path must start with /: #{path.inspect}" unless path.is_a?(String) && path.start_with?("/")

        @route = [verb, path].freeze
      end

      def valid_status?(code)
        code.is_a?(Integer) && STATUS_RANGE.cover?(code)
      end
    end

    attr_reader :env

    def initialize(env = {})
      @env = env
    end

    def request
      @request ||= Rack::Request.new(env)
    end

    def principal
      env[PRINCIPAL_KEY]
    end

    def call(**)
      raise NotImplementedError, "#{self.class} must implement #call"
    end

    private

    def not_found(detail = nil)
      raise Boto::Error::NotFound.new(detail)
    end

    def bad_request(detail = nil)
      raise Boto::Error::BadRequest.new(detail)
    end

    def unprocessable(errors, detail = nil)
      raise Boto::Error::Unprocessable.new(errors, detail)
    end

    def unauthorized(detail = nil)
      raise Boto::Error::Unauthorized.new(nil, detail)
    end
  end
end
