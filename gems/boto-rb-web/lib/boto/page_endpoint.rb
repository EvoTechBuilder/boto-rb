# frozen_string_literal: true

module Boto
  # A page: a component with a route. Route, params and plugin declarations are the endpoint's (Endpoint::Dsl).
  class PageEndpoint < Component
    extend Endpoint::Dsl::Routing
    extend Endpoint::Dsl::Parameters
    extend Endpoint::Dsl::Security
    extend Endpoint::Dsl::RateLimit
    extend Endpoint::Dsl::Middlewares

    DEFAULT_LAYOUT = :application
    LAYOUT_MESSAGE = "layout must be a Symbol or false"
    NO_INPUT = Boto::Params::EMPTY
    EMPTY_ENV = {}.freeze
    RESERVED_NAME = :env
    RESERVED_MESSAGE = "env is reserved for the request"

    class << self
      # Each param is read from the path (or query) by Boto::Params, and gets a reader like an input.
      def param(name, type, **options)
        reserve!(name)
        super
        declared_params[name] = type
        define_method(name) { @inputs.fetch(name) }
      end

      def state(name, *, **, &)
        reserve!(name)
        super
      end

      # Kept with the declared type (Boto::Params::Definition has only the built one), for the compiler's types.
      def declared_params = @declared_params ||= {}

      # Coerces the params the way an endpoint does, then builds the page and runs its mount.
      def build(env: EMPTY_ENV, **attrs)
        page = instance_for(**attrs)
        page.attach_request(env)
        page.mount
        page.clear_changes!
        page
      end

      # The page with its params coerced and no mount: what reads the page without loading its data (the channels).
      def instance_for(**attrs)
        ensure_known_attributes!(attrs)
        new(params.call(path: attrs, query: NO_INPUT, body: NO_INPUT), attrs.slice(*definition.state_names))
      end

      # Symbol name of the layout in _layouts/, or false for a page without one. Inherited by subclasses.
      def layout(name = nil)
        return declare_layout(name) unless name.nil?
        return @layout if defined?(@layout)

        superclass.respond_to?(:layout) ? superclass.layout : DEFAULT_LAYOUT
      end

      private

      def reserve!(name)
        raise ArgumentError, RESERVED_MESSAGE if name == RESERVED_NAME
      end

      def declare_layout(name)
        raise ArgumentError, LAYOUT_MESSAGE unless name == false || name.is_a?(Symbol)

        @layout = name
      end

      def ensure_known_attributes!(attrs)
        unknown = attrs.keys - params.names - definition.state_names
        raise ArgumentError, "unknown attributes: #{unknown.join(", ")}" if unknown.any?
      end
    end

    def env = @env || EMPTY_ENV

    # A frozen env (no request) gets an empty Hash: Rack caches the parsed cookies in the env.
    def request = @request ||= Rack::Request.new(env.frozen? ? {} : env)

    def principal = env[Boto::Endpoint::PRINCIPAL_KEY]

    # Runtime use: the page reads the request from env from here on (the build calls it before mount).
    def attach_request(env)
      @env = env
      @request = nil
      self
    end

    private

    # As in the endpoint: the page answers 404 through the app's error response (in mount, say).
    def not_found(detail = nil)
      raise Boto::Error::NotFound.new(detail)
    end

    def set_cookie(name, value, **options) = Boto::Web::PageCookies.set(env, name, value, **options)

    def delete_cookie(name, **options) = Boto::Web::PageCookies.delete(env, name, **options)
  end
end
