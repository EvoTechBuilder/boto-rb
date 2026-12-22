# frozen_string_literal: true

module Boto
  class App
    # Runs an endpoint of this app in the same process (proposal 0058: the view calls its endpoints this way). The env
    # is the request's, already through the caller's plugins, so only the endpoint's guard runs here. Answers the
    # serialized return, the value a JSON response would carry, or raises the Boto::Error the HTTP answer would be.
    class InProcessCall
      # The failure of an Operation::Result, with the status and code the HTTP answer of that failure would have.
      class Failure < Boto::Error
        attr_reader :status, :code

        def initialize(status, code, detail)
          @status = status
          @code = code
          super(detail)
        end

        def self.of(failure)
          new(FAILURE_STATUSES.fetch(failure.code, UNPROCESSABLE), failure.code, failure.message)
        end

        def message = detail || Rack::Utils::HTTP_STATUS_CODES.fetch(status)

        def to_response = Boto::Problem.response(status, detail: detail, code: code)
      end

      # The :auth plugin of the target refused the request: its status (401) and challenge headers.
      class Rejected < Boto::Error
        attr_reader :status, :headers

        def initialize(status, headers)
          @status = status
          @headers = headers
          super(nil)
        end

        def to_response = Boto::Problem.response(status, headers: headers.except(CONTENT_TYPE))
      end

      AUTHENTICATED_STATUS = 200
      AUTHENTICATED = ->(_env) { [AUTHENTICATED_STATUS, {}.freeze, [].freeze] }
      CONTENT_TYPE = "content-type"
      EVENTS_MESSAGE = "%<name>s declares events, so it cannot be invoked in process"
      SOCKET_MESSAGE = "%<name>s declares a socket, so it cannot be invoked in process"
      UNREGISTERED_MESSAGE = "%<endpoint>s is not an endpoint of this app (%<from>s -> %<to>s)"
      AUTHENTICATE_MESSAGE = "%<to>s is called by %<from>s, which already authenticated: declare the same authenticate"
      SKIP_MESSAGE = "%<from>s skips :auth and %<to>s does not: " \
                     "the call would run :auth without the request's principal"

      def initialize(catalog:, env_name:)
        @catalog = catalog
        @cookie_policy = Boto::Endpoint::Cookies::Policy.new(env_name: env_name).freeze
      end

      # params are keyword args of the endpoint, Strings are coerced as in HTTP. Errors of the call are raised as-is.
      def invoke(endpoint_class, env, **params)
        entry = running_entry!(endpoint_class)
        authenticate!(endpoint_class, env)
        args = arguments(entry, params)
        entry.guard&.check!(env, args)
        opened = open_count(env)
        serialize(entry, run(entry, env, args))
      ensure
        close_opened(env, opened)
      end

      # Boot only: the caller already ran :auth, so the target must not need another principal.
      def check_invocable!(from:, to:)
        [from, to].each { |endpoint| registered!(endpoint, from: from, to: to) }
        raise BootError, format(AUTHENTICATE_MESSAGE, from: from.name, to: to.name) unless same_auth?(from, to)
        return unless skips_auth?(from) && !skips_auth?(to)

        raise BootError, format(SKIP_MESSAGE, from: from.name, to: to.name)
      end

      private

      # The target's own :auth runs against the request: the caller may skip :auth or use another strategy, and a
      # principal left in the env by it must not open an endpoint that authenticates differently.
      def authenticate!(endpoint_class, env)
        auth = @catalog.auth_by_endpoint[endpoint_class]
        return unless auth

        status, headers, = auth.call(env, AUTHENTICATED)
        raise Rejected.new(status, headers) unless status == AUTHENTICATED_STATUS
      end

      def running_entry!(endpoint_class)
        entry = @catalog.entry_for(endpoint_class)
        raise ArgumentError, "#{endpoint_class.inspect} is not an endpoint of this app" unless entry
        raise ArgumentError, format(EVENTS_MESSAGE, name: endpoint_class.name) if entry.events
        raise ArgumentError, format(SOCKET_MESSAGE, name: endpoint_class.name) if entry.socket

        entry
      end

      # The kwargs take the path slot of Params, keyed by name as the router gives them. body: goes through the schema,
      # as RequestInput.body_args does for HTTP.
      def arguments(entry, params)
        return entry.endpoint.params.call(path: params, query: EMPTY, body: EMPTY) unless entry.body_schema

        args = entry.endpoint.params.call(path: params.except(:body), query: EMPTY, body: EMPTY)
        args.merge(body: RequestInput.coerce_body(entry.body_schema, params[:body]))
      end

      def run(entry, env, args)
        # The cookies the call queues stay in the env; the response that closes the request applies them.
        env[Boto::Endpoint::Cookies::POLICY_KEY] = @cookie_policy if entry.endpoint.cookies?
        result = entry.endpoint.new(env).call(**args)
        return result unless result.is_a?(Boto::Operation::Result)
        raise Failure.of(result.failure) unless result.success?

        result.value
      end

      # A Redirect is not the return the schema declares: the caller gets it as it is, to follow or not.
      def serialize(entry, value)
        return nil if value.nil?
        return value if value.is_a?(Boto::Endpoint::Redirect)

        ResponseBuilder.serialize_value(entry, value)
      end

      def registered!(endpoint, from:, to:)
        return if @catalog.entry_for(endpoint)

        raise BootError, format(UNREGISTERED_MESSAGE, endpoint: endpoint.name, from: from.name, to: to.name)
      end

      def same_auth?(from, to) = from.authentication == to.authentication

      def skips_auth?(endpoint) = endpoint.skipped_plugins.include?(AUTH_PLUGIN)

      def open_count(env)
        env[Boto::PubSub::Helpers::SUBSCRIPTIONS_KEY]&.size || 0
      end

      # Closes only what this call opened: the caller's subscriptions stay open for its own response.
      def close_opened(env, from)
        return unless from

        open = env[Boto::PubSub::Helpers::SUBSCRIPTIONS_KEY]
        return unless open && open.size > from

        open.drop(from).each(&:close)
      end
    end
  end
end
