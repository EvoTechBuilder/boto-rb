# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"

# A store that publishes messages inside subscribe, after the subscription exists and before the endpoint reads its
# snapshot: the race the subscribe-first order must survive.
module StreamAppSupport
  class RacingStore < Boto::PubSub::MemoryStore
    def initialize(messages)
      super()
      @messages = messages
    end

    def subscribe(channels, queue_size:)
      subscription = super
      @messages.each do |event, data, id|
        publish("orders", Boto::PubSub.encode(event, data, id))
      end
      subscription
    end
  end

  class FakeIO
    attr_reader :text

    def initialize
      @text = +""
      @closed = false
    end

    def write(chunk)
      @text << chunk
      chunk.bytesize
    end

    def flush = nil

    def close = @closed = true

    def closed? = @closed
  end

  module Helpers
    def bind_store(store)
      plugin = Boto::Plugins::PubSub.new(env_name: "test", store: store, error_output: StringIO.new)
      StreamAppShop.bind_app(Boto::ProjectContext.new(name: "shop", env_name: "test", env: nil, plugins: [plugin]))
      store
    end

    def build_app(streams: Boto::Configuration::Streams::DEFAULTS)
      Boto::App.new(namespace: StreamAppShop, env_name: "production", error_output: @error_output, streams: streams)
    end

    def settings(**options) = Boto::Configuration::Streams::DEFAULTS.with(**options)

    def env_for(path, extra = {}) = Rack::MockRequest.env_for(path, extra)
  end
end

module StreamAppShop
  extend Boto::ProjectApp::Namespace

  class Status < Boto::Schema
    field :state, String
  end

  class Orders < Boto::Endpoint
    get "/orders/:id"
    param :id, Integer
    events status: Status

    def call(id:)
      updates = subscribe "orders"
      not_found if id == 404
      stream(updates) { |events| events.forward updates }
    end
  end

  class Snapshot < Boto::Endpoint
    get "/snapshot"
    events status: Status

    def call
      updates = subscribe "orders"
      stream(updates) do |events|
        events.emit :status, { state: "snapshot" }, id: 1
        events.forward updates, after: 1
      end
    end
  end

  class Ticks < Boto::Endpoint
    get "/ticks"
    events status: Status

    def call = stream { |events| events.emit :status, { state: "ready" } }
  end

  class Resume < Boto::Endpoint
    get "/resume"
    events status: Status

    def call = stream { |events| events.emit :status, { state: events.last_id.to_s } }
  end

  class Plain < Boto::Endpoint
    get "/plain"
    events status: Status

    def call = { ok: true }
  end

  class Crash < Boto::Endpoint
    get "/crash"
    events status: Status

    def call
      subscribe "orders"
      raise "boom"
    end
  end
end
