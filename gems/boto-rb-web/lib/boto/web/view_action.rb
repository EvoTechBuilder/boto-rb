# frozen_string_literal: true

module Boto
  module Web
    # The action route of an endpoint view (proposal 0058). Its declarations are the endpoint's, so the core runs the
    # action through the endpoint's :auth, skip, authenticate, authorize, rate_limit and middlewares. Then the
    # dispatcher runs the action, with an invoker of this request for the endpoints the view calls.
    class ViewAction < Boto::Endpoint
      class << self
        attr_accessor :view, :runtime, :builder

        def name = view ? view.name : super

        # A subclass per view, built at boot; the core compiles it and runs it through the builder, with no route.
        def for(view, runtime, builder)
          klass = Class.new(self)
          klass.view = view
          klass.runtime = runtime
          klass.builder = builder
          Mirror.copy(klass, view.endpoint)
        end
      end

      def call(**)
        env[Boto::App::ROUTE_KEY] = AppExtension::ACTIONS_PATH
        envelope = env[PageRoute::ENVELOPE_KEY]
        browser = Browser.for_envelope(envelope, env)
        status, body = self.class.runtime.dispatcher.call(envelope, env:, invoker: invoker(browser), browser:)
        response = Transports.json(status, body)
        PageCookies.apply(env, response.headers)
        response
      end

      private

      def invoker(browser) = EndpointInvoker.new(self.class.builder, env, browser:)
    end
  end
end
