# frozen_string_literal: true

require "json"
require "rack/mock_request"
require "rack/utils"
require "uri"
require_relative "provider_flow"
require_relative "rack_client_factory"

# The login tests: a provider config loaded against an app in Rack (the token call is a POST, which the factory of
# RackClientFactory does not answer), and the browser's part of the flow: the redirect to the provider, then the
# callback's params as the query string gives them.
module LoginHelpers
  PROVIDER = "corp"
  OIDC_OPTIONS = {
    issuer: Boto::Oidc::Testing::FakeProvider::ISSUER, client_id: ProviderFlow::CLIENT_ID,
    client_secret: ProviderFlow::CLIENT_SECRET, redirect_uri: ProviderFlow::REDIRECT_URI
  }.freeze
  JSON_TYPE = "application/json"
  CONTENT_TYPE = "content-type"

  class FormClient < RackClientFactory::Client
    def self.for(app) = ->(_uri) { new(app) }

    def post(path, headers, body)
      response = @mock.post(path, rack_env(headers).merge(input: body))
      RackClientFactory::Response.new(status: response.status, headers: response.headers, body: [response.body])
    end

    private

    def rack_env(headers)
      headers.to_h { |name, value| [rack_key(name.to_s), value] }
    end

    def rack_key(name)
      name == CONTENT_TYPE ? "CONTENT_TYPE" : "HTTP_#{name.upcase.tr('-', '_')}"
    end
  end

  # Answers every request with the same JSON body, as a userinfo endpoint would.
  class JsonApp
    def initialize(body, status = 200)
      @body = body
      @status = status
    end

    def call(_env) = [@status, { CONTENT_TYPE => JSON_TYPE }, [JSON.generate(@body)]]
  end

  # Strips the id_token from the token reply, so the login meets a provider that sent none.
  class WithoutIdToken
    def initialize(app)
      @app = app
    end

    def call(env)
      status, headers, body = @app.call(env)
      return [status, headers, body] unless env["PATH_INFO"] == Boto::Oidc::Testing::FakeProvider::TOKEN_PATH

      [status, headers, [JSON.generate(JSON.parse(body.join).except("id_token"))]]
    end
  end

  def oidc_login(app, config: {}, options: {}, http: nil)
    provider_config = Boto::Oidc::ProviderConfig.build(provider: PROVIDER, options: OIDC_OPTIONS.merge(config),
                                                       env_name: "production")
    loaded = provider_config.load!(client_factory: FormClient.for(app))
    Boto::Oidc::Login.new(provider: PROVIDER, loaded:, options: provider_config.login_options.merge(options), http:)
  end

  def userinfo_http(app)
    Boto::OAuth2::HttpClient.new(hosts: [URI(Boto::Oidc::Testing::FakeProvider::ISSUER).host],
                                 client_factory: FormClient.for(app))
  end

  def callback_params(login, session, app, return_to: nil)
    uri = URI(login.authorization_url(session, return_to:).to_s)
    location = Rack::MockRequest.new(app).get(uri.request_uri).headers["location"]
    Rack::Utils.parse_query(URI(location).query)
  end

  def log_in(login, session, app, return_to: nil)
    login.complete(session, callback_params(login, session, app, return_to:))
  end
end
