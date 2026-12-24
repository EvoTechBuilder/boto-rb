# frozen_string_literal: true

require "test_helper"
require "async"
require "rack/mock"
require "rack/utils"
require "stringio"
require "json"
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

  def test_a_live_child_adds_its_channel_and_the_frame_names_its_path
    _status, _headers, body = shop_app.call(stream_env(show_token(1), components: [badge_entry(1)]))
    @store.publish("stock:1", Boto::PubSub.encode(:stock_changed, {}, 6))
    io = deliver(body)

    frame = %({"channel":"stock:1","paths":[["boto-stock-badge:0"]]})
    assert_includes io.text, "event: stock_changed\ndata: #{frame}\n\n"
  end

  def test_a_channel_of_another_product_does_not_reach_the_stream
    _status, _headers, body = shop_app.call(stream_env(show_token(1), components: [badge_entry(1)]))
    @store.publish("stock:2", Boto::PubSub.encode(:stock_changed, {}, 7))
    io = deliver(body)

    refute_includes io.text, "event:"
  end

  def test_a_tampered_child_snapshot_is_refused_before_the_stream
    tampered = badge_entry(1).merge("snapshot" => stock_token(1).sub(/.\z/) { |last| last == "A" ? "B" : "A" })
    status, _headers, _body = shop_app.call(stream_env(show_token(1), components: [tampered]))

    assert_equal 400, status
  end

  def test_a_components_param_that_is_not_json_is_refused_before_the_stream
    app = shop_app # before the token: booting the app is what links the view to its endpoint
    env = Rack::MockRequest.env_for("#{EVENTS}?view=#{Rack::Utils.escape(show_token(1))}&components=nope")
    status, _headers, _body = app.call(env)

    assert_equal 400, status
  end

  private

  def shop_app
    Boto::App.new(namespace: ShopProject, plugins: [], env_name: "test", env: ENV_HASH,
                  error_output: StringIO.new, extensions: [Boto::Web::AppExtension.new],
                  extension_options: { web: {} }, project_layout: ShopLayout::LAYOUT)
  end

  def show_token(id) = app_snapshot.dump(ShopProject::Views::Products::Show.instance_for(id: id))

  def stock_token(id) = app_snapshot.dump(ShopProject::Components::StockBadge.new({ product_id: id }))

  def badge_entry(id) = { "path" => ["boto-stock-badge:0"], "snapshot" => stock_token(id) }

  # components: the live children the browser sends, each as its path and signed snapshot.
  def stream_env(token, components: nil)
    query = "view=#{Rack::Utils.escape(token)}"
    query += "&components=#{Rack::Utils.escape(JSON.generate(components))}" if components
    Rack::MockRequest.env_for("#{EVENTS}?#{query}")
  end

  # Runs the stream body as the server would: the sibling fiber stops the store once the queued messages are written.
  def deliver(body)
    io = FakeIO.new
    Sync do |task|
      task.async do
        sleep STOP_DELAY
        @store.stop
      end
      body.call(io)
    end
    io
  end
end
