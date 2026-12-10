# frozen_string_literal: true

require "minitest/autorun"
require "rack/mock"
require "securerandom"
require "boto"

SOLUTION_ROOT = File.expand_path("../../..", __dir__)
# Fixed values for the tests only: the JWT secret signs the tokens, and BOTO_DEMO=1 turns the demo accounts on.
# The tests that need the demo off call the operations with demo_enabled: false, because one process boots once.
TEST_ENV = { "JWT_SECRET" => "test-jwt-secret-for-helpdesk-tests-only-0123456789abcdef", "BOTO_DEMO" => "1" }.freeze
BOOT = Boto::Boot.new(Boto::Botofile.load(File.join(SOLUTION_ROOT, "Botofile")), root: SOLUTION_ROOT, env: TEST_ENV)
APP = BOOT.app("tickets", env_name: "test")

# Fixtures built with the app's own repositories, and requests that carry a token or a file.
module TicketsSupport
  PASSWORD = "password-for-tests-1"
  TOKEN_SECONDS = 900
  MULTIPART_TYPE = "multipart/form-data; boundary=tickets-test-boundary"

  def new_user(role: "customer", demo: false, password: PASSWORD)
    Tickets::UserRepository.create(email: "user-#{SecureRandom.hex(6)}@example.test", name: "Ana", role:, demo:,
                                   password_digest: Boto::Security::Password.hash(password))
  end

  def new_ticket(customer: new_user, status: "open", priority: "normal")
    Tickets::TicketRepository.create(subject: "Impressora", status:, priority:, customer_id: customer.id,
                                     opened_at: Time.now, due_at: Time.now + 3600)
  end

  def token_for(user)
    Tickets.app.plugin(:auth).issue_token({ sub: user.id, role: user.role }, expires_in: TOKEN_SECONDS)
  end

  # Tokens that must be refused: signed with another secret, or already expired (issued in the past, no sleep).
  def token_signed_with(secret)
    Boto::Security::Token.issue({ sub: 1, role: "agent" }, expires_in: TOKEN_SECONDS, algorithm: "HS256", secret:)
  end

  def expired_token
    clock = Struct.new(:now).new(Time.now - (TOKEN_SECONDS * 2))
    Boto::Security::Token.issue({ sub: 1, role: "agent" }, expires_in: TOKEN_SECONDS, algorithm: "HS256",
                                                           secret: TEST_ENV.fetch("JWT_SECRET"), clock:)
  end

  def http(method, path, body: nil, token: nil, cookie: nil, env: {})
    env = { "CONTENT_TYPE" => "application/json" }.merge(env)
    env["HTTP_AUTHORIZATION"] = "Bearer #{token}" if token
    env["HTTP_COOKIE"] = "refresh_token=#{cookie}" if cookie
    env[:input] = JSON.generate(body) if body
    Rack::MockRequest.new(APP).request(method.to_s.upcase, path, env)
  end

  # The Set-Cookie line of the refresh cookie in a response, or nil when the response sets none.
  def refresh_set_cookie(response)
    response.headers["set-cookie"].to_s.split("\n").find { _1.start_with?("refresh_token=") }
  end

  # The value the browser keeps: what the response sets, up to the first attribute.
  def refresh_value(response) = refresh_set_cookie(response)&.then { _1[/\Arefresh_token=([^;]*)/, 1] }

  # A refresh token of a family, stored as the endpoints store it; the raw token is what the test sends back.
  def stored_refresh(user, expires_at: Time.now + 3600, family: Boto::Security::Token.random)
    token = Boto::Security::Token.random
    Tickets::RefreshTokenRepository.create(user_id: user.id, family:, expires_at:,
                                           token_digest: Tickets::Sessions::TokenDigest.of(token))
    token
  end

  # One file part of a multipart/form-data body: the bytes are what the type is sniffed from.
  def upload(path, content:, filename: "anexo.png", token: nil)
    http(:post, path, token:, env: { "CONTENT_TYPE" => MULTIPART_TYPE, :input => multipart_body(content, filename) })
  end

  # Binary on purpose: the bytes of a file are not UTF-8 text, and joining them to a UTF-8 string would fail.
  def multipart_body(content, filename)
    head = "--tickets-test-boundary\r\n" \
           "Content-Disposition: form-data; name=\"file\"; filename=\"#{filename}\"\r\n" \
           "Content-Type: application/octet-stream\r\n\r\n"
    head.b + content.b + "\r\n--tickets-test-boundary--\r\n".b
  end

  def json(response) = JSON.parse(response.body)

  # A subscription of the app's store, the way a stream holds one: what publish sends to the channel lands in its queue.
  def listen(channel) = Tickets.app.plugin(:pubsub).store.subscribe([channel], queue_size: 10)

  # The next message of a subscription, or nil: pop waits up to the timeout and does not sleep.
  def next_event(subscription) = subscription.pop(timeout: 0.1)

  # The principal the auth plugin gives an endpoint for a token of this user: symbol keys, as the JWT scheme returns.
  def principal_of(user) = { sub: user.id, role: user.role }
end

# Every test runs in a transaction that is rolled back, so the rows of one test never reach the next.
module RollbackEachTest
  def run(...) = Tickets::TicketRepository.test_transaction { super }
end

Minitest::Test.include(TicketsSupport)
Minitest::Test.prepend(RollbackEachTest)
