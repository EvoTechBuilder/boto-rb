# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "support/stream_app_fixtures"

module SocketAppSchemas
  class Ping < Boto::Schema
    field :text, String
  end

  class Status < Boto::Schema
    field :state, String
  end
end

# Stands in for :auth (boto-rb-security is not a dependency of the core): a bearer token gives a principal.
class SocketAuth < Boto::Plugin
  TOKENS = { "Bearer secret" => "ana", "Bearer admin" => "admin" }.freeze
  CHALLENGE = { "www-authenticate" => "Bearer" }.freeze

  def self.plugin_name = :auth

  def call(env, app)
    principal = TOKENS[env["HTTP_AUTHORIZATION"]]
    return Boto::Problem.response(401, headers: CHALLENGE) unless principal

    env[Boto::Endpoint::PRINCIPAL_KEY] = principal
    app.call(env)
  end

  private

  def configure(**) = nil
end

module SocketAppShop
  extend Boto::ProjectApp::Namespace

  class Chat < Boto::Endpoint
    get "/chat"
    socket receives: { ping: SocketAppSchemas::Ping }, sends: { status: SocketAppSchemas::Status }

    def call = connect { |socket| socket.emit :status, { state: "ready" } }
  end

  class Room < Boto::Endpoint
    get "/rooms/:id"
    param :id, Integer
    socket receives: { ping: SocketAppSchemas::Ping }

    def call(id:) = connect { |socket| socket.emit :status, { state: id.to_s } }
  end

  class Guarded < Boto::Endpoint
    get "/guarded"
    socket receives: { ping: SocketAppSchemas::Ping }
    authorize { |principal| principal == "admin" }

    def call = connect { |socket| socket.emit :status, { state: "admin" } }
  end

  class Feed < Boto::Endpoint
    get "/feed/:id"
    param :id, Integer
    socket receives: { ping: SocketAppSchemas::Ping }

    def call(id:)
      updates = subscribe "orders"
      not_found if id == 404
      connect(updates) { |socket| socket.emit :status, { state: "feed" } }
    end
  end

  class GuardedFeed < Boto::Endpoint
    get "/guarded/feed"
    socket receives: { ping: SocketAppSchemas::Ping }
    authorize { |principal| principal == "admin" }

    def call
      subscribe "orders"
      connect { |socket| socket.emit :status, { state: "feed" } }
    end
  end

  class Unadopted < Boto::Endpoint
    get "/unadopted"
    socket receives: { ping: SocketAppSchemas::Ping }

    def call
      subscribe "orders"
      { ok: true }
    end
  end

  class Cookie < Boto::Endpoint
    get "/cookie"
    socket receives: { ping: SocketAppSchemas::Ping }
    sets_cookie :visit

    def call
      set_cookie(:visit, "1")
      connect { |socket| socket.emit :status, { state: "cookie" } }
    end
  end

  class Hold < Boto::Endpoint
    get "/hold"
    socket receives: { ping: SocketAppSchemas::Ping }

    def call = connect { |_socket| sleep 0.05 }
  end

  class Mixed < Boto::Endpoint
    get "/mixed"
    events status: SocketAppSchemas::Status

    def call = connect { |_socket| nil }
  end

  class Ticks < Boto::Endpoint
    get "/ticks"
    events status: SocketAppSchemas::Status

    def call = stream { |events| events.emit :status, { state: "ready" } }
  end

  # Subscribes inside the connect block, where nothing hands the subscription to the connection.
  class LateSubscribe < Boto::Endpoint
    get "/lazy"
    socket receives: { ping: SocketAppSchemas::Ping }, sends: { status: SocketAppSchemas::Status }

    def call
      connect do |socket|
        subscribe "orders"
        socket.emit :status, { state: "late" }
      end
    end
  end

  class LateCrash < Boto::Endpoint
    get "/lazy/crash"
    socket receives: { ping: SocketAppSchemas::Ping }

    def call
      connect do
        subscribe "orders"
        raise "boom"
      end
    end
  end

  class LateHold < Boto::Endpoint
    get "/lazy/hold"
    socket receives: { ping: SocketAppSchemas::Ping }

    def call
      connect do
        subscribe "orders"
        sleep 0.05
      end
    end
  end

  # Subscribes in the call without adopting it: closed before the connect block runs.
  class Orphan < Boto::Endpoint
    get "/orphan"
    socket receives: { ping: SocketAppSchemas::Ping }, sends: { status: SocketAppSchemas::Status }

    def call
      subscribe "orders"
      connect { |socket| socket.emit :status, { state: "orphan" } }
    end
  end

  module V1
    class Live < Boto::Endpoint
      get "/live"
      socket receives: { ping: SocketAppSchemas::Ping }

      def call = connect { |socket| socket.emit :status, { state: "live" } }
    end
  end
end

module SocketAppSupport
  HANDSHAKE = {
    "rack.protocol" => ["websocket"], "HTTP_SEC_WEBSOCKET_VERSION" => "13",
    "HTTP_SEC_WEBSOCKET_KEY" => "dGhlIHNhbXBsZSBub25jZQ=="
  }.freeze
  TOKEN = { "HTTP_AUTHORIZATION" => "Bearer secret" }.freeze
  # base64url of "secret": the token a browser sends in Sec-WebSocket-Protocol (see SubprotocolToken).
  PROTOCOL_TOKEN = "boto.bearer.c2VjcmV0"
  ALLOWED_ORIGIN = "https://painel.loja.com"

  def bind_pub_sub(store)
    plugin = Boto::Plugins::PubSub.new(env_name: "test", store: store, error_output: StringIO.new)
    SocketAppShop.bind_app(Boto::ProjectContext.new(name: "socket", env_name: "test", env: nil, plugins: [plugin]))
    store
  end

  def build_app(streams: Boto::Configuration::Streams::DEFAULTS, sockets: Boto::Configuration::Sockets::DEFAULTS,
                api_versions: {}, plugins: [SocketAuth.new(env_name: "test")])
    Boto::App.new(namespace: SocketAppShop, env_name: "production", error_output: @error_output, streams: streams,
                  sockets: sockets, api_versions: api_versions, plugins: plugins)
  end

  def socket_env(path, extra = {}) = Rack::MockRequest.env_for(path, HANDSHAKE.merge(TOKEN, extra))
end
