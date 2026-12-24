# frozen_string_literal: true

require "test_helper"
require "support/websocket_client"
require "support/websocket_solution_helpers"
require "json"
require "net/http"
require "tmpdir"

# Real `boto run` processes: the sockets, the pub/sub relay and the token checks all go over localhost.
class Boto::CLI::IntegrationWebsocketTest < Minitest::Test
  include WebsocketSolutionHelpers

  ACCEPTED = 101
  REFUSED = 401
  WRONG_TOKEN = "not-the-token"
  OTHER_SECRET = "another-secret-that-is-also-longer-than-32-bytes"
  SAY_ALICE = { "event" => "say", "data" => { "text" => "hello" } }.freeze

  def test_a_message_from_one_socket_reaches_the_other_through_pubsub
    with_websocket_server do |port, prefix|
      assert_relays_between_sockets(port, prefix)
    end
  end

  def test_the_pubsub_relay_works_behind_the_gateway_under_the_service_path
    with_websocket_server(gateway: true) do |port, prefix|
      assert_relays_between_sockets(port, prefix)
    end
  end

  def test_a_bearer_token_in_the_subprotocol_is_checked_before_the_upgrade
    with_websocket_server do |port, prefix|
      accepted = open_socket(port, prefix, bearer_protocol(DEV_TOKEN))
      assert_equal BOTO_PROTOCOL, accepted.headers["sec-websocket-protocol"]
      accepted.close

      assert_refused(port, prefix, bearer_protocol(WRONG_TOKEN))
      assert_refused(port, prefix, nil)
    end
  end

  def test_a_jwt_in_the_subprotocol_is_checked_before_the_upgrade
    with_websocket_server(plugins: JWT_PLUGINS) do |port, prefix|
      token = jwt_token({ "sub" => "ana" })
      accepted = open_socket(port, prefix, bearer_protocol(token))
      accepted.close

      forged = jwt_token({ "sub" => "ana" }, secret: OTHER_SECRET)
      assert_refused(port, prefix, bearer_protocol(forged))
      assert_refused(port, prefix, nil)
    end
  end

  def test_a_publish_from_a_post_reaches_the_socket
    with_websocket_server do |port, prefix|
      listener = open_socket(port, prefix, bearer_protocol(DEV_TOKEN))
      response = post_announce(port, prefix, "shipped")

      assert_equal "200", response.code
      assert_equal({ "event" => "say", "data" => { "text" => "shipped" } }, listener.read_event)
      listener.close
    end
  end

  def test_telemetry_keeps_the_token_out_of_the_process_output
    Dir.mktmpdir do |log_root|
      log = File.join(log_root, TELEMETRY_LOG)
      with_websocket_server(plugins: BEARER_TELEMETRY_PLUGINS, log:) do |port, prefix|
        socket = open_socket(port, prefix, bearer_protocol(DEV_TOKEN))
        socket.send_event("say", { "text" => "hi" })
        socket.read_event
        socket.close
      end

      output = File.read(log)
      assert_includes output, ROOM_PATH, "the requests must be logged, or the check proves nothing"
      refute_includes output, DEV_TOKEN
      refute_includes output, base64url(DEV_TOKEN)
    end
  end

  private

  # Two sockets on the room: one sends, the other reads the message back through the relay.
  def assert_relays_between_sockets(port, prefix)
    sender = open_socket(port, prefix, bearer_protocol(DEV_TOKEN))
    receiver = open_socket(port, prefix, bearer_protocol(DEV_TOKEN))
    sender.send_event("say", { "text" => "hello" })

    assert_equal SAY_ALICE, receiver.read_event
  ensure
    sender&.close
    receiver&.close
  end

  def open_socket(port, prefix, bearer)
    client = connect_room(port, prefix, bearer)
    assert_equal ACCEPTED, client.status, "the handshake must upgrade: #{client.body}"
    client
  end

  def assert_refused(port, prefix, bearer)
    refused = connect_room(port, prefix, bearer)
    assert_equal REFUSED, refused.status
  ensure
    refused&.close
  end

  def connect_room(port, prefix, bearer)
    protocols = bearer ? [BOTO_PROTOCOL, bearer] : [BOTO_PROTOCOL]
    WebSocketClient.connect(port, "#{prefix}#{ROOM_PATH}", protocols:)
  end

  def post_announce(port, prefix, text)
    request = Net::HTTP::Post.new("#{prefix}#{ANNOUNCE_PATH}",
                                  "content-type" => "application/json", "authorization" => "Bearer #{DEV_TOKEN}")
    request.body = JSON.generate(text:)
    Net::HTTP.start(HOST, port) { |http| http.request(request) }
  end
end
