# frozen_string_literal: true

require "test_helper"
require "async"
require "rack/mock"
require "rack/utils"
require "stringio"
require "support/web_app_helpers"
require "support/shop_layout"
require "support/shop/src/schemas/product_schema"
require "support/shop/src/endpoints/products/show"
require "support/shop/src/views/products/show"
require "support/shop/src/schemas/me_schema"
require "support/shop/src/schemas/stock_schema"
require "support/shop/src/endpoints/me/show"
require "support/shop/src/endpoints/products/stock"
require "support/shop/src/components/current_user"
require "support/shop/src/components/stock_badge"

# The live stream of an endpoint view: it subscribes to the channels of the view, with the params of its endpoint.
class Boto::Web::EndpointViewStreamTest < Minitest::Test
  include WebAppHelpers

  EVENTS = "/_boto/web/events"
  # The stream closes from a sibling fiber once the messages published before it are drained (see the core's writer).
  STOP_DELAY = 0.01

  # Accumulates what the stream writes; the frames are checked as text.
  class FakeIO
    attr_reader :text

    def initialize = @text = +""

    def write(chunk)
      @text << chunk
      chunk.bytesize
    end

    def flush = nil
    def close = nil
  end

  # The pub/sub helpers of the view's subscribe find the project's plugin through its booted context.
  def setup
    @store = Boto::PubSub::MemoryStore.new
    ShopProject.extend(Boto::ProjectApp::Namespace)
    pubsub = Boto::Plugins::PubSub.new(env_name: "test", store: @store, error_output: StringIO.new)
    ShopProject.bind_app(Boto::ProjectContext.new(name: "shop", env_name: "test", env: ENV_HASH, plugins: [pubsub]))
  end

  def test_the_stream_of_a_view_carries_the_messages_of_its_channel
    status, _headers, body = shop_app.call(stream_env(show_token(1)))
    @store.publish("product:1", Boto::PubSub.encode(:price_changed, {}, 4))
    io = deliver(body)

    assert_equal 200, status
    assert_includes io.text, %(id: 4\nevent: price_changed\ndata: {"channel":"product:1"}\n\n)
  end

  def test_only_the_channel_of_the_view_reaches_its_stream
    _status, _headers, body = shop_app.call(stream_env(show_token(1)))
    @store.publish("product:2", Boto::PubSub.encode(:price_changed, {}, 5))
    io = deliver(body)

    refute_includes io.text, "event:"
  end

  private

  def shop_app
    Boto::App.new(namespace: ShopProject, plugins: [], env_name: "test", env: ENV_HASH,
                  error_output: StringIO.new, extensions: [Boto::Web::AppExtension.new],
                  extension_options: { web: {} }, project_layout: ShopLayout::LAYOUT)
  end

  def show_token(id) = app_snapshot.dump(ShopProject::Views::Products::Show.instance_for(id: id))

  def stream_env(token) = Rack::MockRequest.env_for("#{EVENTS}?view=#{Rack::Utils.escape(token)}")

  # Runs the stream body as the server would: the sibling fiber stops the store once the queued messages are written.
  def deliver(body)
    io = FakeIO.new
    Sync do |task|
      task.async { sleep STOP_DELAY; @store.stop }
      body.call(io)
    end
    io
  end
end
