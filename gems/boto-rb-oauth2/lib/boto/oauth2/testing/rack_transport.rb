# frozen_string_literal: true

require "rack/mock_request"
require "uri"

module Boto
  module OAuth2
    module Testing
      # Stands in for HttpClient in tests: the same post(url, form:, headers:) call, answered by a Rack app in-process.
      class RackTransport
        FORM_TYPE = "application/x-www-form-urlencoded"

        def initialize(app)
          @mock = Rack::MockRequest.new(app)
        end

        def post(url, form:, headers: {})
          options = rack_headers(headers).merge(input: URI.encode_www_form(form), "CONTENT_TYPE" => FORM_TYPE)
          response = @mock.post(url, options)
          HttpClient::Response.new(status: response.status, headers: response.headers, body: response.body)
        end

        private

        def rack_headers(headers)
          headers.to_h { |name, value| ["HTTP_#{name.to_s.upcase.tr('-', '_')}", value] }
        end
      end
    end
  end
end
