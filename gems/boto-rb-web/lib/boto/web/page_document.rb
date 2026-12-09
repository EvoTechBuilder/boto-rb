# frozen_string_literal: true

module Boto
  module Web
    # The HTML of a view: its root tag inside its layout, with the request's head (csrf token) and the view's title.
    # Used by the view's responder (PageResponder) for the GET of the endpoint.
    module PageDocument
      HTML_TYPE = "text/html; charset=utf-8"
      TAG = "boto-view"
      ROOT_PATH = ""

      module_function

      def render(runtime, page, env)
        html = runtime.renderer.render_root(page, tag: TAG, path: ROOT_PATH)
        runtime.layouts.render(page.class.layout, context(runtime, page, env), html)
      end

      def context(runtime, page, env)
        script_name = env["SCRIPT_NAME"].to_s
        head = Head.html(script_name:, csrf_token: csrf_token(env))
        runtime.layouts.context(title: title(runtime, page), head:,
                                asset_path: ->(name) { runtime.assets.path(name, script_name:) })
      end

      # The page's own title when it defines one, else the project's name.
      def title(runtime, page) = page.respond_to?(:title) ? page.title : runtime.project_name

      # The masked token of the session, for the meta tag; only when the sessions plugin has run for this request.
      def csrf_token(env)
        return unless defined?(Boto::Plugins::Csrf) && env[Boto::Plugins::Sessions::SESSION_ENV]

        Boto::Plugins::Csrf.token(env)
      end
    end
  end
end
