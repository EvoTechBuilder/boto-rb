# frozen_string_literal: true

module Boto
  module Web
    # The page of a failed view request: the status and its reason, no detail (the detail stays in the JSON answers).
    module ErrorPage
      DEFAULT_REASON = "Error"
      TEMPLATE = <<~HTML
        <!DOCTYPE html>
        <html>
        <head><meta charset="utf-8"><title>%<title>s</title></head>
        <body><h1>%<title>s</h1></body>
        </html>
      HTML

      module_function

      def html(status)
        title = Html.escape("#{status} #{Rack::Utils::HTTP_STATUS_CODES.fetch(status, DEFAULT_REASON)}")
        format(TEMPLATE, title:)
      end
    end
  end
end
