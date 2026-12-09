# frozen_string_literal: true

module Boto
  class App
    # Whether a request prefers an HTML answer: its Accept names text/html, and no JSON type comes before it.
    module HtmlPreference
      ACCEPT_KEY = "HTTP_ACCEPT"
      HTML = "text/html"
      JSON = "application/json"

      module_function

      def html?(accept)
        return false unless accept&.include?(HTML)

        json = accept.index(JSON)
        json.nil? || accept.index(HTML) < json
      end
    end
  end
end
