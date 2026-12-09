# frozen_string_literal: true

module Boto
  module Web
    # The endpoint of one view: its route, params and plugin declarations are the view's, so the core runs it like any
    # endpoint. The call renders the page, or, when the transport set an envelope, runs the action (see Transports::Http).
    class PageRoute < Boto::Endpoint
      ENVELOPE_KEY = "boto.web.envelope"
      # The declarations a View keeps in the same instance variables as an endpoint (see Endpoint::Dsl).
      DECLARATIONS = %i[@route @params @skipped_plugins @authentication @authorization @rate_limit_rule @middlewares].freeze

      class << self
        attr_accessor :view, :runtime

        def name = view ? view.name : super

        # A subclass per view, built at boot; the core compiles and routes it like a discovered endpoint.
        def for(view, runtime)
          klass = Class.new(self)
          klass.view = view
          klass.runtime = runtime
          DECLARATIONS.each { |ivar| klass.instance_variable_set(ivar, view.instance_variable_get(ivar)) }
          klass
        end
      end

      def call(**args)
        return action_response if env[ENVELOPE_KEY]

        page_response(args)
      end

      private

      def page_response(args)
        page = self.class.view.build(env:, **args)
        body = PageDocument.render(self.class.runtime, page, env)
        App::RackResponse.new(status: 200, headers: PageCookies.apply(env, { "content-type" => PageDocument::HTML_TYPE }),
                              body: [body])
      end

      # The transport left the page's route here; an action is the raw route until the dispatcher names it.
      def action_response
        env[Boto::App::ROUTE_KEY] = AppExtension::ACTIONS_PATH
        status, body = self.class.runtime.dispatcher.call(env[ENVELOPE_KEY], env:)
        response = Transports.json(status, body)
        PageCookies.apply(env, response.headers)
        response
      end

    end
  end
end
