# frozen_string_literal: true

require "test_helper"

class KitchenLoginCreateTest < Minitest::Test
  def test_a_right_password_signs_in_and_goes_to_the_kitchen
    user = new_user(role: "cook")

    response = sign_in(user.email)

    assert_equal 303, response.status
    assert_equal "/", response.headers["location"]
    assert_equal({ "id" => user.id, "email" => user.email, "role" => "cook" },
                 json(http(:get, "/me", cookie: cookie_of(response))))
  end

  def test_a_wrong_password_goes_back_to_the_page_signed_out
    user = new_user

    response = sign_in(user.email, "wrong-password")

    assert_equal 303, response.status
    assert_equal "/login?failed=true", response.headers["location"]
    assert_equal 401, http(:get, "/me", cookie: cookie_of(response)).status
  end

  def test_an_unknown_email_goes_back_the_same_way_as_a_wrong_password
    wrong = sign_in(new_user.email, "wrong-password")
    unknown = sign_in("nobody@example.test")

    assert_equal [wrong.status, wrong.headers["location"]], [unknown.status, unknown.headers["location"]]
  end

  def test_the_sixth_try_in_a_minute_for_one_email_is429
    user = new_user
    5.times { sign_in(user.email, "wrong-password") }

    assert_equal 429, sign_in(user.email, "wrong-password").status
  end

  def test_the_page_after_a_failure_says_so
    response = http(:get, "/login?failed=true", accept: "text/html")

    assert_includes response.body, "E-mail ou senha inválidos."
  end

  # The page's form posts natively, form-encoded, with the token in authenticity_token.
  def test_the_native_form_post_signs_in
    user = new_user
    page = http(:get, "/login", accept: "text/html")
    form = URI.encode_www_form(email: user.email, password: PASSWORD, authenticity_token: csrf_of(page))

    response = Rack::MockRequest.new(APP).post("/login",
                                               "HTTP_HOST" => "example.org",
                                               "HTTP_COOKIE" => cookie_of(page),
                                               "CONTENT_TYPE" => "application/x-www-form-urlencoded", input: form)

    assert_equal [303, "/"], [response.status, response.headers["location"]], response.body
  end

  def test_a_post_without_the_csrf_token_is_refused
    user = new_user
    page = http(:get, "/login")

    response = http(:post, "/login", body: { email: user.email, password: PASSWORD }, cookie: cookie_of(page))

    assert_equal 403, response.status
  end

  def test_a_demo_user_signs_in_after_seeding_with_the_demo_password
    Kitchen::Demo::Seed.call(env: TEST_ENV)

    response = sign_in("waiter@kitchen.example", Kitchen::Demo::Accounts::PASSWORD)

    assert_equal "/", response.headers["location"]
    assert_equal "waiter", json(http(:get, "/me", cookie: cookie_of(response)))["role"]
  end
end
