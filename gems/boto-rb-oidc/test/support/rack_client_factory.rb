# frozen_string_literal: true

require "rack/mock_request"

# The client HttpClient drives, answered in process by a Rack app, so load! can read a FakeProvider with no network.
module RackClientFactory
  Response = Data.define(:status, :headers, :body)

  class Client
    def initialize(app)
      @mock = Rack::MockRequest.new(app)
    end

    def get(path, headers, _body = nil)
      response = @mock.get(path, headers.to_h { |name, value| ["HTTP_#{name.to_s.upcase.tr('-', '_')}", value] })
      Response.new(status: response.status, headers: response.headers, body: [response.body])
    end

    def close = nil
  end

  module_function

  def for(app) = ->(_uri) { Client.new(app) }
end
