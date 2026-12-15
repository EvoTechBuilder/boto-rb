# frozen_string_literal: true

require "test_helper"
require "async"
require "rack/mock"
require "rack/utils"
require "stringio"
require "json"
require "support/app/endpoints/live"
require "support/app/views/live"
require "support/app/endpoints/ticket"
require "support/app/views/ticket"
require "support/app/endpoints/watched"
require "support/app/views/watched"
require "support/app_layout"
require "support/view_builder"

# The live stream of a view: GET <base>/_boto/web/events?view=, run through the view's pipeline and the App's streams.
class Boto::Web::SseTest < Minitest::Test
  include ViewBuilder

  SECRET = "0123456789abcdef0123456789abcdef-web-sse"
  TOKEN = "alpha"
  ENV_HASH = { "BOTO_SECRET_KEY" => SECRET }.freeze
  EVENTS = "/_boto/web/events"
  STREAM_TYPE = "text/event-stream"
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

  def setup
    WebAppProject.extend(Boto::ProjectApp::Namespace)
    @store = Boto::PubSub::MemoryStore.new
    bind_plugins([Boto::Plugins::PubSub.new(env_name: "test", store: @store, error_output: StringIO.new)])
  end

  def test_published_message_reaches_the_stream_as_its_event_with_the_channel_as_data
    app = build_app
    status, headers, body = app.call(stream_env(live_token(1)))
    @store.publish("orders:1", Boto::PubSub.encode(:order_placed, { "total" => 9 }, 7))
    io = deliver(body)

    assert_equal 200, status
    assert_equal STREAM_TYPE, headers["content-type"]
    assert_includes io.text, %(id: 7\nevent: order_placed\ndata: {"channel":"orders:1"}\n\n)
    refute_includes io.text, "total"
  end

  def test_last_event_id_skips_the_messages_up_to_the_cursor
    app = build_app
    _status, _headers, body = app.call(stream_env(live_token(1), "HTTP_LAST_EVENT_ID" => "7"))
    @store.publish("orders:1", Boto::PubSub.encode(:order_placed, {}, 7))
    @store.publish("orders:1", Boto::PubSub.encode(:order_placed, {}, 8))
    io = deliver(body)

    assert_includes io.text, "id: 8\n"
    refute_includes io.text, "id: 7\n"
  end

  def test_only_the_channels_of_the_view_reach_its_stream
    app = build_app
    _status, _headers, body = app.call(stream_env(live_token(1)))
    @store.publish("orders:2", Boto::PubSub.encode(:order_placed, {}, 3))
    io = deliver(body)

    refute_includes io.text, "event:"
  end

  def test_view_without_subscribe_is_refused_with_400
    status, _headers, body = build_app.call(stream_env(snapshot.dump(build_view(WebAppProject::Views::Ticket, id: 3))))

    assert_equal 400, status
    assert_equal "error", JSON.parse(body.first).fetch("reason")
  end

  def test_forged_snapshot_is_refused_with_400
    status, _headers, body = build_app.call(stream_env("forged"))

    assert_equal 400, status
    assert_equal "invalid_snapshot", JSON.parse(body.first).fetch("reason")
  end

  def test_missing_view_param_is_refused_with_400
    status, _headers, body = build_app.call(Rack::MockRequest.env_for(EVENTS, bearer))

    assert_equal 400, status
    assert_equal "invalid_snapshot", JSON.parse(body.first).fetch("reason")
  end

  def test_without_pubsub_in_the_project_the_stream_is_503
    bind_plugins([])
    status, headers, = build_app.call(stream_env(live_token(1)))

    assert_equal 503, status
    assert_equal "application/problem+json", headers["content-type"]
  end

  def test_full_registry_refuses_the_stream_with_503_and_retry_after
    app = build_app(streams: Boto::Configuration::Streams::DEFAULTS.with(max_connections: 1, max_per_client: 1))
    held = app.call(stream_env(live_token(1)))[2]

    status, headers, = app.call(stream_env(live_token(1)))

    assert_equal 503, status
    assert_equal "5", headers["retry-after"]
    held.close
  end

  def test_opening_the_stream_reads_the_channels_without_running_the_mount
    app = build_app # the boot binds the view to its endpoint, which instance_for reads
    token = snapshot.dump(WebAppProject::Views::Watched.instance_for(id: 1))
    status, = app.call(stream_env(token))

    assert_equal 200, status
  end

  def test_view_auth_refuses_the_stream_without_a_token
    status, = build_app.call(Rack::MockRequest.env_for("#{EVENTS}?view=#{Rack::Utils.escape(live_token(1))}"))

    assert_equal 401, status
  end

  private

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

  def bind_plugins(plugins)
    WebAppProject.bind_app(Boto::ProjectContext.new(name: "web_app", env_name: "test", env: ENV_HASH, plugins: plugins))
  end

  def build_app(streams: Boto::Configuration::Streams::DEFAULTS)
    Boto::App.new(namespace: WebAppProject, plugins: [auth], env_name: "test", env: ENV_HASH,
                  error_output: StringIO.new, extensions: [Boto::Web::AppExtension.new],
                  extension_options: { web: {} }, streams: streams, project_layout: WebAppLayout::LAYOUT)
  end

  def auth = Boto::Plugins::Auth.new(env_name: "test", strategy: :bearer, tokens: [TOKEN])

  def bearer = { "HTTP_AUTHORIZATION" => "Bearer #{TOKEN}" }

  def snapshot = Boto::Web::Snapshot.build(env: ENV_HASH, environment: "test", ttl: 3600)

  def live_token(id) = snapshot.dump(build_view(WebAppProject::Views::Live, id:))

  def stream_env(token, extra = {})
    Rack::MockRequest.env_for("#{EVENTS}?view=#{Rack::Utils.escape(token)}", bearer.merge(extra))
  end
end
