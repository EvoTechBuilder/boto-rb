# frozen_string_literal: true

module Boto
  class App
    # The page that sends a browser off the site after an unsafe form request. A redirect answering a form submit
    # is checked by form-action 'self' in CSP; a meta refresh is a plain navigation that the policy does not govern.
    module ExitPage
      OK = 200
      HTML_TYPE = "text/html; charset=utf-8"
      NO_STORE = "no-store"
      TEMPLATE = <<~HTML
        <!DOCTYPE html>
        <meta http-equiv="refresh" content="0; url=%<href>s">
        <a href="%<href>s">Continue</a>
      HTML

      module_function

      def response(url)
        [OK, { "content-type" => HTML_TYPE, "cache-control" => NO_STORE }, [format(TEMPLATE, href: Rack::Utils.escape_html(url))]]
      end
    end
  end
end
