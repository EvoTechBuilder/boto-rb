# frozen_string_literal: true

require "rack/mock"
require "json"

# Requests against a Boto::App of the web fixtures (test/support/app), shared by the app tests.
module WebAppHelpers
  SECRET = "0123456789abcdef0123456789abcdef-web-app"
  TOKEN = "alpha"
  ENV_HASH = { "BOTO_SECRET_KEY" => SECRET }.freeze
  ACTIONS = "/_boto/web"
  AUTHORIZATION = "HTTP_AUTHORIZATION"

  def build_app(plugins: [auth], namespace: WebAppProject)
    Boto::App.new(namespace: namespace, plugins: plugins, env_name: "test", env: ENV_HASH, error_output: StringIO.new,
                  extensions: [Boto::Web::AppExtension.new], extension_options: { web: {} },
                  project_layout: WebAppLayout::LAYOUT)
  end

  def auth = Boto::Plugins::Auth.new(env_name: "test", strategy: :bearer, tokens: [TOKEN])

  def bearer = { AUTHORIZATION => "Bearer #{TOKEN}" }

  def app_snapshot = Boto::Web::Snapshot.build(env: ENV_HASH, environment: "test", ttl: 3600)

  def action_envelope(view, action, args = {})
    { "v" => 1, "kind" => "action", "view" => view, "path" => [], "changed" => {}, "action" => action, "args" => args }
  end

  def get(app, path, headers = {}) = Rack::MockRequest.new(app).get(path, headers)

  def post_envelope(app, envelope, headers = {})
    Rack::MockRequest.new(app).post(ACTIONS, headers.merge("CONTENT_TYPE" => "application/json", input: JSON.generate(envelope)))
  end
end
