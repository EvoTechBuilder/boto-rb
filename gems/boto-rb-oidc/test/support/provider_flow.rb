# frozen_string_literal: true

require "json"
require "rack/mock_request"
require "rack/utils"
require "uri"

# Runs the provider's login in process, the way a client does: the authorization redirect, then the token call.
module ProviderFlow
  CLIENT_ID = "app-1"
  CLIENT_SECRET = "client-secret"
  REDIRECT_URI = "https://app.test/callback"
  FORM_TYPE = "application/x-www-form-urlencoded"

  # Adapts the provider to the HttpClient call the KeySet makes: the body arrives already decoded.
  class Http
    def initialize(app)
      @mock = Rack::MockRequest.new(app)
    end

    def get(url, **)
      response = @mock.get(url)
      Boto::OAuth2::HttpClient::Response.new(status: response.status, headers: response.headers,
                                             body: JSON.parse(response.body))
    end
  end

  module_function

  def new_provider(**)
    Boto::Oidc::Testing::FakeProvider.new(client_id: CLIENT_ID, client_secret: CLIENT_SECRET,
                                          redirect_uri: REDIRECT_URI, **)
  end

  def issue_id_token(provider, nonce:)
    code = authorization_code(provider, nonce)
    JSON.parse(token_reply(provider, code).body).fetch("id_token")
  end

  def authorization_code(provider, nonce)
    query = URI.encode_www_form(response_type: "code", client_id: CLIENT_ID, redirect_uri: REDIRECT_URI,
                                state: "state-1", nonce: nonce)
    location = Rack::MockRequest.new(provider).get("/authorize?#{query}").headers["location"]
    Rack::Utils.parse_query(URI(location).query).fetch("code")
  end

  def token_reply(provider, code)
    form = URI.encode_www_form(grant_type: "authorization_code", code: code, redirect_uri: REDIRECT_URI,
                               client_id: CLIENT_ID, client_secret: CLIENT_SECRET)
    Rack::MockRequest.new(provider).post("/token", input: form, "CONTENT_TYPE" => FORM_TYPE)
  end
end
