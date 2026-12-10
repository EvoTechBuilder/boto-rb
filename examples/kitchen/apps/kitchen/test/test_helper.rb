# frozen_string_literal: true

require "minitest/autorun"
require "rack/mock"
require "securerandom"
require "boto"

SOLUTION_ROOT = File.expand_path("../../..", __dir__)
# Fixed values for the tests only: the session secret signs the cookie, and BOTO_DEMO=1 turns the demo accounts on.
# The tests that need the demo off call the rules with demo_enabled: false or with an env without the variable.
TEST_ENV = { "BOTO_SECRET_KEY" => "test-secret-for-kitchen-tests-only-0123456789abcdef", "BOTO_DEMO" => "1" }.freeze
BOOT = Boto::Boot.new(Boto::Botofile.load(File.join(SOLUTION_ROOT, "Botofile")), root: SOLUTION_ROOT, env: TEST_ENV)
APP = BOOT.app("kitchen", env_name: "test")

# Fixtures built with the app's own repositories, and requests that carry the session cookie and the CSRF token.
module KitchenSupport
  PASSWORD = "password-for-tests-1"
  CSRF_META = /name="csrf-token" content="([^"]+)"/

  def new_user(role: "waiter", demo: false, password: PASSWORD)
    Kitchen::UserRepository.create(email: "user-#{SecureRandom.hex(6)}@example.test", role:, demo:,
                                   password_digest: Boto::Security::Password.hash(password))
  end

  def login_input(email, password = PASSWORD)
    Kitchen::LoginInputSchema.coerce("email" => email, "password" => password)
  end

  # Sends one request through the whole app. The host is set because Rack::MockRequest does not send one.
  def http(method, path, body: nil, cookie: nil, csrf: nil, accept: "application/json")
    env = { "HTTP_HOST" => "example.org", "HTTP_ACCEPT" => accept, "CONTENT_TYPE" => "application/json" }
    env["HTTP_COOKIE"] = cookie if cookie
    env["HTTP_X_CSRF_TOKEN"] = csrf if csrf
    env[:input] = JSON.generate(body) if body
    Rack::MockRequest.new(APP).request(method.to_s.upcase, path, env)
  end

  # The cookie a response sets, ready to send back: the name=value pair before the first ';'.
  def cookie_of(response) = response.headers["set-cookie"]&.split(";")&.first

  # Signs in the way the login form does: reads the page's token, then posts the credentials with it.
  def sign_in(email, password = PASSWORD)
    page = http(:get, "/login", accept: "text/html")
    http(:post, "/login", body: { email:, password: }, cookie: cookie_of(page), csrf: csrf_of(page))
  end

  def json(response) = JSON.parse(response.body)

  # The CSRF token of a page: the <meta name="csrf-token"> of its head, which the page's POSTs send back.
  def csrf_of(response) = response.body[CSRF_META, 1]

  # The session cookie after a login and the token that its POSTs send back (the token belongs to that session).
  def session_for(user)
    cookie = cookie_of(sign_in(user.email))
    [cookie, csrf_of(http(:get, "/login", cookie:, accept: "text/html"))]
  end

  def new_dish(name: "Carne", station: "grill", price: BigDecimal("12.50"))
    Kitchen::DishRepository.create(name:, station:, price:, prep_minutes: 15)
  end

  # Places an order of one dish through the operation, so the fixture is the one the app writes.
  def place_order(dish, quantity: 1, table_number: 1)
    Kitchen::Orders::Place.call(table_number:, items: [{ dish_id: dish.id, quantity: }]).value
  end

  def listen(channel) = Kitchen.app.plugin(:pubsub).store.subscribe([channel], queue_size: 10)

  def next_event(subscription) = subscription.pop(timeout: 0.1)
end

# Every test runs in a transaction that is rolled back, so the rows of one test never reach the next.
module RollbackEachTest
  def run(...) = Kitchen::UserRepository.test_transaction { super }
end

Minitest::Test.include(KitchenSupport)
Minitest::Test.prepend(RollbackEachTest)
