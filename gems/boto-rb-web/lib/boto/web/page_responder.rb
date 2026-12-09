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
        page = @view.build(value, invoker: EndpointInvoker.new(@builder, env))
        [OK, html_headers, [PageDocument.render(@runtime, page, env)]]
      end

      def error(status, _env) = [status, html_headers, [ErrorPage.html(status)]]

      private

      # A new Hash per answer: the core merges its own headers into the triple.
      def html_headers = { "content-type" => PageDocument::HTML_TYPE }
    end
  end
end
