# frozen_string_literal: true

require "test_helper"
require "async"
require "fileutils"
require "tmpdir"
require "support/socket_app_fixtures"

class Boto::AppSocketEndpointTest < Minitest::Test
  include SocketAppSupport

  PROBLEM_TYPE = "application/problem+json"

  def setup
    @error_output = StringIO.new
    @store = bind_pub_sub(Boto::PubSub::MemoryStore.new)
  end

  def test_socket_answers_ok_with_handshake_headers_and_no_content_type
    status, headers, body = build_app.call(socket_env("/chat"))

    assert_equal 200, status
    assert_equal "websocket", headers["rack.protocol"]
    assert_equal "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=", headers["sec-websocket-accept"]
    refute headers.key?("content-type")
    body.close
  end

  def test_plain_get_without_upgrade_needs_upgrade_after_auth_and_authorize
    response = build_app.call(Rack::MockRequest.env_for("/chat", TOKEN))

    assert_equal 426, response[0]
    assert_equal PROBLEM_TYPE, response[1]["content-type"]
    assert_equal "13", response[1]["sec-websocket-version"]
  end

  def test_plain_get_runs_the_call_and_answers_its_not_found
    status, headers = build_app.call(Rack::MockRequest.env_for("/feed/404", TOKEN))

    assert_equal 404, status
    assert_equal PROBLEM_TYPE, headers["content-type"]
  end

  def test_plain_get_closes_the_subscriptions_the_call_opened
    app = build_app
    response = app.call(Rack::MockRequest.env_for("/feed/200", TOKEN))

    assert_equal 426, response[0]
    refute_respond_to response[2], :call
    assert_equal 0, @store.channel_count
    assert_equal 0, app.streams.count
  end

  def test_invalid_key_is_400_and_closes_the_subscriptions
    app = build_app
    status, = app.call(socket_env("/feed/200", "HTTP_SEC_WEBSOCKET_KEY" => "not-base64!"))

    assert_equal 400, status
    assert_equal 0, @store.channel_count
    assert_equal 0, app.streams.count
  end

  def test_missing_token_is_unauthorized_and_the_call_does_not_run
    status, = build_app.call(Rack::MockRequest.env_for("/feed/200", HANDSHAKE))

    assert_equal 401, status
    assert_equal 0, @store.channel_count
  end

  def test_foreign_origin_is_forbidden_and_the_call_does_not_run
    status, = build_app.call(Rack::MockRequest.env_for("/feed/200", TOKEN.merge("HTTP_ORIGIN" => "https://evil.example")))

    assert_equal 403, status
    assert_equal 0, @store.channel_count
  end

  def test_authorize_refuses_and_the_call_does_not_run
    status, = build_app.call(socket_env("/guarded/feed"))

    assert_equal 403, status
    assert_equal 0, @store.channel_count
  end

  def test_authorize_refuses_before_the_handshake_is_checked
    status, = build_app.call(socket_env("/guarded"))

    assert_equal 403, status
  end

  def test_authorize_passes_then_the_handshake_is_checked
    status, = build_app.call(socket_env("/guarded", "HTTP_AUTHORIZATION" => "Bearer admin"))

    assert_equal 200, status
  end

  def test_invalid_param_is_an_error_before_the_handshake
    status, = build_app.call(socket_env("/rooms/abc"))

    assert_equal 422, status
  end

  def test_invalid_param_is_422_and_the_call_does_not_run
    status, = build_app.call(socket_env("/feed/abc"))

    assert_equal 422, status
    assert_equal 0, @store.channel_count
  end

  def test_head_needs_upgrade
    status, = build_app.call(socket_env("/chat", "REQUEST_METHOD" => "HEAD"))

    assert_equal 426, status
  end

  def test_foreign_origin_is_forbidden_before_the_auth_even_with_a_cookie
    response = build_app.call(Rack::MockRequest.env_for("/chat", "HTTP_ORIGIN" => "https://evil.example",
                                                                 "HTTP_COOKIE" => "_session=1"))

    assert_equal 403, response[0]
    assert_equal PROBLEM_TYPE, response[1]["content-type"]
  end

  def test_origin_listed_in_sockets_is_allowed
    sockets = Boto::Configuration::Sockets::DEFAULTS.with(origins: [ALLOWED_ORIGIN])
    status, = build_app(sockets:).call(socket_env("/chat", "HTTP_ORIGIN" => ALLOWED_ORIGIN))

    assert_equal 200, status
  end

  def test_token_in_the_subprotocol_reaches_the_auth
    protocols = "boto.v1, #{PROTOCOL_TOKEN}"
    env = socket_env("/chat", "HTTP_SEC_WEBSOCKET_PROTOCOL" => protocols).except("HTTP_AUTHORIZATION")
    status, headers, body = build_app.call(env)

    assert_equal 200, status
    assert_equal "boto.v1", headers["sec-websocket-protocol"]
    body.close
  end

  def test_not_found_inside_call_is_json_and_leaves_no_subscriber
    status, headers = build_app.call(socket_env("/feed/404"))

    assert_equal 404, status
    assert_equal PROBLEM_TYPE, headers["content-type"]
    assert_equal 0, @store.channel_count
  end

  def test_block_runs_only_when_the_server_calls_the_body
    body = build_app.call(socket_env("/chat"))[2]
    io = StreamAppSupport::FakeIO.new

    assert_empty io.text
    body.call(io)

    assert_includes io.text, "ready"
    assert_predicate io, :closed?
  end

  def test_connect_missing_is_an_error_that_closes_the_subscriptions
    status, headers = build_app.call(socket_env("/unadopted"))

    assert_equal 500, status
    assert_equal PROBLEM_TYPE, headers["content-type"]
    assert_includes @error_output.string, "declares a socket, so it must return connect"
    assert_equal 0, @store.channel_count
  end

  def test_events_endpoint_that_connects_is_an_error
    status, = build_app.call(Rack::MockRequest.env_for("/mixed", TOKEN))

    assert_equal 500, status
    assert_includes @error_output.string, "declares events, so it must return stream"
  end

  def test_cookie_set_in_call_goes_into_the_triple
    _status, headers, = build_app.call(socket_env("/cookie"))

    assert_includes headers["set-cookie"], "visit=1"
  end

  def test_socket_takes_the_slot_of_an_sse_stream
    app = build_app(streams: Boto::Configuration::Streams::DEFAULTS.with(max_connections: 1))
    app.call(Rack::MockRequest.env_for("/ticks", TOKEN))

    status, = app.call(socket_env("/chat"))

    assert_equal 503, status
  end

  def test_second_socket_of_the_same_principal_is_rate_limited
    app = build_app(streams: Boto::Configuration::Streams::DEFAULTS.with(max_per_client: 1))
    app.call(socket_env("/chat"))

    status, = app.call(socket_env("/chat"))

    assert_equal 429, status
  end

  def test_closing_the_body_without_a_call_frees_the_slot
    app = build_app(streams: Boto::Configuration::Streams::DEFAULTS.with(max_connections: 1))
    app.call(socket_env("/chat"))[2].close

    status, = app.call(socket_env("/chat"))

    assert_equal 200, status
  end

  def test_draining_refuses_new_sockets_as_unavailable
    app = build_app
    app.drain!

    status, = app.call(socket_env("/chat"))

    assert_equal 503, status
  end

  def test_drain_closes_an_open_connection
    app = build_app
    body = app.call(socket_env("/hold"))[2]
    io = StreamAppSupport::FakeIO.new

    Sync do |task|
      connection = task.async { body.call(io) }
      sleep 0.01
      app.drain!
      connection.wait
    end

    assert_predicate io, :closed?
    assert_equal 0, app.streams.count
  end

  def test_deprecated_version_answers_the_handshake_with_deprecation_headers
    app = build_app(api_versions: { v1: { deprecated: true, sunset: "2027-06-30" } })

    _status, headers, body = app.call(socket_env("/v1/live"))

    assert_equal "true", headers["deprecation"]
    body.close
  end

  def test_subscription_opened_in_the_block_is_open_while_the_block_runs
    body = build_app.call(socket_env("/lazy"))[2]
    io = StreamAppSupport::CountingIO.new(@store)

    body.call(io)

    assert_includes io.counts, 1
  end

  def test_subscription_opened_in_the_block_is_closed_when_the_block_ends
    body = build_app.call(socket_env("/lazy"))[2]

    body.call(StreamAppSupport::FakeIO.new)

    assert_equal 0, @store.channel_count
  end

  def test_subscription_opened_in_the_block_is_closed_when_the_block_fails
    body = build_app.call(socket_env("/lazy/crash"))[2]

    body.call(StreamAppSupport::FakeIO.new)

    assert_equal 0, @store.channel_count
  end

  def test_drain_closes_a_subscription_opened_in_the_block
    app = build_app
    body = app.call(socket_env("/lazy/hold"))[2]

    Sync do |task|
      connection = task.async { body.call(StreamAppSupport::FakeIO.new) }
      sleep 0.01
      app.drain!
      connection.wait
    end

    assert_equal 0, @store.channel_count
  end

  def test_subscription_left_unadopted_is_closed_before_the_block_runs
    body = build_app.call(socket_env("/orphan"))[2]
    io = StreamAppSupport::CountingIO.new(@store)

    body.call(io)

    refute_includes io.counts, 1
  end

  def test_adopted_subscription_is_open_while_the_block_runs_and_closed_after
    body = build_app.call(socket_env("/feed/1"))[2]
    io = StreamAppSupport::CountingIO.new(@store)

    body.call(io)

    assert_includes io.counts, 1
    assert_equal 0, @store.channel_count
  end

  def test_call_endpoint_refuses_a_socket_endpoint
    builder = nil
    Boto::App.new(namespace: SocketAppShop, env_name: "production", error_output: @error_output,
                  plugins: [SocketAuth.new(env_name: "test")], extensions: [->(kept) { builder = kept }])

    error = assert_raises(ArgumentError) { builder.invoke(SocketAppShop::Chat, socket_env("/chat")) }

    assert_equal "SocketAppShop::Chat declares a socket, so it cannot be invoked in process", error.message
  end
end

# Boot passes the sockets of config/app.rb to the App: an allowed origin gets past the origin check (426 without the
# handshake), a foreign one stops there (403).
class Boto::AppSocketBootTest < Minitest::Test
  FIXTURE = File.expand_path("../../../fixtures/environment", __dir__)
  ORIGIN = "https://painel.loja.com"
  LIVE_ENDPOINT = <<~RUBY
    class Orders::Live < Boto::Endpoint
      get "/live"
      socket receives: { ping: Class.new(Boto::Schema) { field :text, String } }

      def call = connect { |_socket| nil }
    end
  RUBY

  def setup
    @root = Dir.mktmpdir("boto-sockets")
    FileUtils.cp_r(File.join(FIXTURE, "."), @root)
    write("apps/orders/config/app.rb", %(Boto.configure { |app| app.sockets origins: ["#{ORIGIN}"] }))
    write("apps/orders/endpoints/live.rb", LIVE_ENDPOINT)
    @boot = Boto::Boot.new(Boto::Botofile.load(File.join(@root, "Botofile")), root: @root,
                                                                              env: {}, warn_output: StringIO.new)
  end

  def teardown
    @boot.shutdown
    FileUtils.remove_entry(@root)
  end

  def test_boot_passes_the_origins_of_config_app_to_the_app
    app = @boot.app("orders", env_name: "test")

    allowed = app.call(Rack::MockRequest.env_for("/live", "HTTP_ORIGIN" => ORIGIN))
    foreign = app.call(Rack::MockRequest.env_for("/live", "HTTP_ORIGIN" => "https://evil.example"))

    assert_equal [426, 403], [allowed[0], foreign[0]]
  end

  private

  def write(relative_path, content)
    path = File.join(@root, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
