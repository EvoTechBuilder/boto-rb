# frozen_string_literal: true

module Boto
  module Web
    # The endpoint of one view: its route, params and plugin declarations are the view's, so the core runs it like any
    # endpoint. The call renders the page, or, when the transport set an envelope, runs the action (see Transports::Http).
    class PageRoute < Boto::Endpoint
      ENVELOPE_KEY = "boto.web.envelope"
      HTML_TYPE = "text/html; charset=utf-8"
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
        runtime = self.class.runtime
        page = self.class.view.build(env:, **args)
        html = runtime.renderer.render_root(page, tag: "boto-view", path: "")
        body = runtime.layouts.render(self.class.view.layout, layout_context(page), html)
        App::RackResponse.new(status: 200, headers: PageCookies.apply(env, { "content-type" => HTML_TYPE }), body: [body])
      end

      def layout_context(page)
        head = Head.html(script_name: env["SCRIPT_NAME"].to_s, csrf_token: csrf_token)
        self.class.runtime.layouts.context(title: page_title(page), head:)
      end

      # The view's own title when it defines one, else the project's name.
      def page_title(page) = page.respond_to?(:title) ? page.title : self.class.runtime.project_name

      # The transport left the page's route here; an action is the raw route until the dispatcher names it.
      def action_response
        env[Boto::App::ROUTE_KEY] = AppExtension::ACTIONS_PATH
        status, body = self.class.runtime.dispatcher.call(env[ENVELOPE_KEY], env:)
        response = Transports.json(status, body)
        PageCookies.apply(env, response.headers)
        response
      end

      # The masked token of the session, for the meta tag; only when the sessions plugin has run for this request.
      def csrf_token
        return unless defined?(Boto::Plugins::Csrf) && env[Boto::Plugins::Sessions::SESSION_ENV]

        Boto::Plugins::Csrf.token(env)
      end
    end
  end
end
