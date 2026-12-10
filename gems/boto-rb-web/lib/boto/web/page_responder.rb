# frozen_string_literal: true

module Boto
  module Web
    # The HTML of one view (proposal 0058). The endpoint's serialized return mounts the view, which renders inside its
    # layout. The core calls error with the status of a failed request, and the answer is the error page.
    class PageResponder
      OK = 200

      def initialize(view:, builder:, runtime:)
        @view = view
        @builder = builder
        @runtime = runtime
      end

      def call(value, env)
        invoker = EndpointInvoker.new(@builder, env)
        page = @view.build(value, invoker:, params: params_of(env))
        body = PageDocument.render(@runtime, page, env, invoker)
        [OK, PageCookies.apply(env, html_headers), [body]]
      end

      def error(status, _env) = [status, html_headers, [ErrorPage.html(status)]]

      private

      # The params the endpoint ran with: the path params the router matched and the query, read as the endpoint reads
      # them. Only the names the endpoint declares are kept, so the view's inputs are the endpoint's params.
      def params_of(env)
        @view.params.call(path: env[Boto::App::PATH_PARAMS_KEY], query: Boto::App::RequestInput.query_hash(env),
                          body: Boto::Params::EMPTY)
      end

      # A new Hash per answer: the core merges its own headers into the triple.
      def html_headers = { "content-type" => PageDocument::HTML_TYPE }
    end
  end
end
