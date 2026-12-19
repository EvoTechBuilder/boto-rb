# frozen_string_literal: true

require "json"
require "rack/mock_request"
require "uri"

module Boto
  module OAuth2
    module Testing
      # Stands in for HttpClient in tests: the same post and get calls, answered by a Rack app in-process.
      class RackTransport
        FORM_TYPE = "application/x-www-form-urlencoded"
        JSON_SUBTYPE = "json"

        def initialize(app)
          @mock = Rack::MockRequest.new(app)
        end

        def post(url, form:, headers: {})
          options = rack_headers(headers).merge(input: URI.encode_www_form(form), "CONTENT_TYPE" => FORM_TYPE)
          response = @mock.post(url, options)
          HttpClient::Response.new(status: response.status, headers: response.headers, body: response.body)
        end

        # Decodes JSON as HttpClient does, so a profile gets the same body in tests and in production.
        def get(url, headers: {})
          response = @mock.get(url, rack_headers(headers))
          body = json?(response.headers) ? JSON.parse(response.body) : response.body
          HttpClient::Response.new(status: response.status, headers: response.headers, body: body)
        end

        private

        def json?(headers)
          headers["content-type"].to_s.include?(JSON_SUBTYPE)
        end

        def rack_headers(headers)
          headers.to_h { |name, value| ["HTTP_#{name.to_s.upcase.tr('-', '_')}", value] }
        end
      end
    end
  end
end
