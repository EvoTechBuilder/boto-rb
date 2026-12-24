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
    FORM_OPTION_MESSAGE = "body form: must be true or false"
    FORM_FILE_MESSAGE = "body form: true cannot be combined with Boto::FormFile (multipart already takes forms)"
    RETURNS_MESSAGE = "returns must be a Boto::Schema subclass or [subclass]"
    SUMMARY_MESSAGE = "summary must be a non-empty String"
    EVENTS_DUPLICATE_MESSAGE = "events already declared"
    EVENTS_EMPTY_MESSAGE = "events needs at least one event"
    EVENTS_CONFLICT_MESSAGE = "events cannot be combined with returns, body or status"
    EVENT_DUPLICATE_MESSAGE = "events declares the same event name twice"
    EVENT_NAME_MESSAGE = "event name %<name>s must be snake_case and must not start with boto"
    EVENT_SCHEMA_MESSAGE = "event %<name>s must be a Boto::Schema subclass"
    EVENT_NAME = /\A[a-z][a-z0-9_]*\z/
    EVENT_RESERVED_PREFIX = "boto"
    NO_EVENTS = {}.freeze
    STREAM_BLOCK_MESSAGE = "stream needs a block: stream(*subscriptions) { |events| ... }"
    SOCKET_DUPLICATE_MESSAGE = "socket already declared"
    SOCKET_CONFLICT_MESSAGE = "socket cannot be combined with events, returns, body, status or redirects"
    SOCKET_RECEIVES_MESSAGE = "socket receives must be a non-empty Hash of event names to schemas"
    SOCKET_SENDS_MESSAGE = "socket sends must be a Hash of event names to schemas"
    SOCKET_DUPLICATE_EVENT_MESSAGE = "socket declares the same event name twice in one direction"
    SOCKET_GET_MESSAGE = "socket needs a get route"
    CONNECT_BLOCK_MESSAGE = "connect needs a block: connect(*subscriptions) { |socket| ... }"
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
    REDIRECTS_CONFLICT_MESSAGE = "redirects cannot be combined with events"
    REDIRECT_UNDECLARED_MESSAGE = "%<klass>s redirects without declaring redirects: add `redirects` to the class"
    REDIRECT_STATUSES = [302, 303, 307, 308].freeze
    REDIRECT_DEFAULT_STATUS = 303
    REDIRECT_STATUS_MESSAGE = "redirect status must be 302, 303, 307 or 308, not %<value>s"
    REDIRECT_LOCATION_MESSAGE = "redirect location %<value>s must be a path of this site (no //, /\\, control chars)"
    REDIRECT_EXTERNAL_MESSAGE = "redirect location %<value>s from an object must be a String without control chars"
    REDIRECT_UNSAFE_PREFIXES = ["//", "/\\"].freeze
    REDIRECT_CONTROL_PATTERN = /[[:cntrl:]]/
    RateLimitRule = Data.define(:limit, :period, :key)

    # The class-level DSL runs at boot; each group of declarations lives in endpoint/dsl/.
    extend Dsl::Routing
    extend Dsl::Params
    extend Dsl::Responses
    extend Dsl::Security
    extend Dsl::RateLimit
    extend Dsl::Middlewares
    extend Dsl::Events
    extend Dsl::Socket
    extend Dsl::Cookies

    include Cookies

    def self.compile!
      ensure_no_body_conflict!
      ensure_no_auth_skip_conflict!
      ensure_no_authorize_skip_conflict!
      compile_authorization_keys
      compile_rate_limit_key
      params.freeze
      body_schema&.compile!
      return_schema&.compile!
      event_schemas.each_value(&:compile!)
      compile_socket
      self
    end

    def self.compile_socket
      return unless socket?

      raise ArgumentError, SOCKET_GET_MESSAGE if route && route.first != "GET"

      socket_contract.receives.each_value(&:compile!)
      socket_contract.sends.each_value(&:compile!)
    end
    private_class_method :compile_socket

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

    def redirect_to(path, status: REDIRECT_DEFAULT_STATUS)
      ensure_redirect_declared!
      Redirect.new(location: path, status: status)
    end

    # Outside development and test the redirect works without the declaration, as the undeclared cookie does.
    def ensure_redirect_declared!
      return if self.class.redirects?
      return unless Cookies::Policy.new(env_name: app.env_name).strict?

      raise ArgumentError, format(REDIRECT_UNDECLARED_MESSAGE, klass: self.class)
    end

    # Only marks the response: the App runs the block once a slot in the stream registry is reserved.
    def stream(*subscriptions, &block)
      raise ArgumentError, STREAM_BLOCK_MESSAGE unless block

      Boto::Stream::Pending.new(subscriptions: subscriptions.freeze, block: block)
    end

    # Same contract as stream: the App opens the socket only after the handshake is accepted.
    def connect(*subscriptions, &block)
      raise ArgumentError, CONNECT_BLOCK_MESSAGE unless block

      Boto::WebSocket::Pending.new(subscriptions: subscriptions.freeze, block: block)
    end
  end
end
