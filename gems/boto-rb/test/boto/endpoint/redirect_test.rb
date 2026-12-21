# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"

module RedirectShop
  extend Boto::ProjectApp::Namespace

  class Board < Boto::Endpoint
    get "/board"
    redirects

    def call = redirect_to("/after")
  end

  class Title < Boto::Schema
    field :title, String
  end

  # A page: returns the view's value, and redirects when it has nothing to show.
  class Page < Boto::Endpoint
    get "/page"
    redirects
    returns Title

    def call = redirect_to("/after")
  end

  class Bounce < Boto::Endpoint
    get "/bounce"
    redirects
    param :to, String
    param :status, Integer

    def call(to:, status:) = redirect_to(to, status: status)
  end

  class Undeclared < Boto::Endpoint
    get "/undeclared"
    param :to, String

    def call(to:) = redirect_to(to)
  end

  class Login < Boto::Endpoint
    post "/login"
    redirects
    sets_cookie :session_token

    def call
      set_cookie :session_token, "abc"
      redirect_to "/board"
    end
  end

  Target = Data.define(:boto_redirect_location)

  class Outside < Boto::Endpoint
    get "/outside"
    redirects

    def call = redirect_to(RedirectShop::Target.new(boto_redirect_location: "https://idp.example/login"))
  end

  class Quit < Boto::Endpoint
    post "/quit"
    redirects

    def call = redirect_to(RedirectShop::Target.new(boto_redirect_location: "https://idp.example/logout"))
  end

  class Leave < Boto::Endpoint
    post "/leave"
    redirects
    sets_cookie :session_token

    def call
      set_cookie :session_token, "abc"
      redirect_to RedirectShop::Target.new(boto_redirect_location: "https://idp.example/logout")
    end
  end
end

module Boto
  class EndpointRedirectTest < Minitest::Test
    # A ceiling: Ruby 3.4 allocates one object fewer than 4.0 on this path.
    MAX_EXTERNAL_REDIRECT_ALLOCATIONS = 15
    WARMUP_RUNS = 50
    ALLOCATION_WINDOWS = 2

    def test_redirect_to_answers_303_with_location_by_default
      response = Rack::MockRequest.new(app_for("production")).get("/board")

      assert_equal 303, response.status
      assert_equal "/after", response.headers["location"]
    end

    def test_every_accepted_status_reaches_the_response
      app = app_for("production")

      [302, 303, 307, 308].each do |status|
        response = Rack::MockRequest.new(app).get("/bounce", params: { to: "/board", status: status })

        assert_equal status, response.status
        assert_equal "/board", response.headers["location"]
      end
    end

    def test_status_outside_the_accepted_list_raises
      bind("production")

      assert_raises(ArgumentError) { RedirectShop::Bounce.new(env_for("/bounce")).call(to: "/a", status: 301) }
      assert_raises(ArgumentError) { RedirectShop::Bounce.new(env_for("/bounce")).call(to: "/a", status: 200) }
    end

    def test_unsafe_locations_raise
      bind("production")
      endpoint = RedirectShop::Bounce.new(env_for("/bounce"))

      ["https://evil.example", "//evil.example", "/\\evil.example", "/a\r\nSet-Cookie: x=1", "a/relative"].each do |to|
        assert_raises(ArgumentError, to) { endpoint.call(to: to, status: 303) }
      end
    end

    def test_undeclared_redirect_raises_in_test
      bind("test")

      error = assert_raises(ArgumentError) { RedirectShop::Undeclared.new(env_for("/undeclared")).call(to: "/a") }
      assert_includes error.message, "add `redirects`"
    end

    def test_undeclared_redirect_answers_in_production
      response = Rack::MockRequest.new(app_for("production")).get("/undeclared", params: { to: "/board" })

      assert_equal 303, response.status
      assert_equal "/board", response.headers["location"]
    end

    def test_set_cookie_travels_with_the_redirect
      response = Rack::MockRequest.new(app_for("production")).post("/login")

      assert_equal 303, response.status
      assert_equal "/board", response.headers["location"]
      assert_includes Array(response.headers["set-cookie"]).first, "session_token=abc"
    end

    def test_script_name_prefixes_the_location
      response = Rack::MockRequest.new(app_for("production")).get("/board", "SCRIPT_NAME" => "/kitchen")

      assert_equal "/kitchen/after", response.headers["location"]
    end

    def test_redirects_with_events_is_refused_both_ways
      assert_raises(ArgumentError) do
        Class.new(Boto::Endpoint) do
          events ping: Class.new(Boto::Schema) { field :id, Integer }
          redirects
        end
      end
      assert_raises(ArgumentError) do
        Class.new(Boto::Endpoint) do
          redirects
          events ping: Class.new(Boto::Schema) { field :id, Integer }
        end
      end
    end

    def test_redirect_answers_through_an_html_view
      responder = Class.new do
        def call(_value, _env) = [200, { "content-type" => "text/html" }, ["<p>view</p>"]]
        def error(status, _env) = [status, { "content-type" => "text/html" }, ["<h1>error</h1>"]]
      end.new
      app = app_for("production", extensions: [->(builder) { builder.attach_view(RedirectShop::Page, responder) }])

      response = Rack::MockRequest.new(app).get("/page", "HTTP_ACCEPT" => "text/html")

      assert_equal 303, response.status
      assert_equal "/after", response.headers["location"]
    end

    def test_object_location_goes_out_as_it_is
      response = Rack::MockRequest.new(app_for("production")).get("/outside", "SCRIPT_NAME" => "/kitchen")

      assert_equal 303, response.status
      assert_equal "https://idp.example/login", response.headers["location"]
    end

    def test_object_location_keeps_the_set_cookie_of_the_endpoint
      response = Rack::MockRequest.new(app_for("production")).post("/leave")

      assert_equal "https://idp.example/logout", response.headers["location"]
      assert_includes Array(response.headers["set-cookie"]).first, "session_token=abc"
    end

    def test_invoke_hands_the_external_redirect_to_the_caller
      builder = nil
      app_for("production", extensions: [->(kept) { builder = kept }])

      redirect = builder.invoke(RedirectShop::Outside, env_for("/outside"))

      assert_instance_of Boto::Endpoint::Redirect, redirect
      assert_equal "https://idp.example/login", redirect.location
      assert_equal 303, redirect.status
    end

    def test_object_without_the_method_raises
      bind("production")

      assert_raises(ArgumentError) { Boto::Endpoint::Redirect.new(location: Object.new, status: 303) }
    end

    def test_object_location_with_control_chars_raises
      bind("production")
      target = RedirectShop::Target.new(boto_redirect_location: "https://idp.example/\r\nSet-Cookie: x=1")

      assert_raises(ArgumentError) { Boto::Endpoint::Redirect.new(location: target, status: 303) }
    end

    def test_object_location_is_marked_external
      bind("production")

      redirect = Boto::Endpoint::Redirect.new(location: RedirectShop::Target.new(boto_redirect_location: "https://idp.example"),
                                              status: 303)

      assert redirect.external
      assert_equal "https://idp.example", redirect.location
    end

    def test_form_post_html_to_outside_answers_an_exit_page
      response = Rack::MockRequest.new(app_for("production")).post("/quit", "HTTP_ACCEPT" => "text/html")

      assert_equal 200, response.status
      assert_nil response.headers["location"]
      assert_includes response.body, %(<meta http-equiv="refresh" content="0; url=https://idp.example/logout">)
    end

    def test_get_html_to_outside_keeps_the_redirect
      response = Rack::MockRequest.new(app_for("production")).get("/outside", "HTTP_ACCEPT" => "text/html")

      assert_equal 303, response.status
      assert_equal "https://idp.example/login", response.headers["location"]
    end

    def test_form_post_json_to_outside_keeps_the_redirect
      response = Rack::MockRequest.new(app_for("production")).post("/quit", "HTTP_ACCEPT" => "application/json")

      assert_equal 303, response.status
      assert_equal "https://idp.example/logout", response.headers["location"]
    end

    def test_form_post_html_to_the_site_keeps_the_redirect
      response = Rack::MockRequest.new(app_for("production")).post("/login", "HTTP_ACCEPT" => "text/html")

      assert_equal 303, response.status
      assert_equal "/board", response.headers["location"]
    end

    def test_form_post_html_to_outside_keeps_the_set_cookie_on_the_exit_page
      response = Rack::MockRequest.new(app_for("production")).post("/leave", "HTTP_ACCEPT" => "text/html")

      assert_equal 200, response.status
      assert_includes response.body, "https://idp.example/logout"
      assert_includes Array(response.headers["set-cookie"]).first, "session_token=abc"
    end

    def test_every_unsafe_method_answers_an_exit_page
      redirect = Boto::Endpoint::Redirect.new(location: RedirectShop::Target.new(boto_redirect_location: "https://idp.example"),
                                              status: 303)

      %w[POST PUT PATCH DELETE].each do |method|
        env = { "REQUEST_METHOD" => method, "HTTP_ACCEPT" => "text/html" }
        status, headers, = Boto::App::ResponseBuilder.redirect_response(redirect, env)

        assert_equal 200, status, method
        assert_nil headers["location"], method
      end
    end

    def test_external_get_redirect_allocates_the_same_objects_per_request
      application = app_for("production")
      env = Rack::MockRequest.env_for("/outside")

      assert_operator measure_allocations { application.call(env) }, :<=, MAX_EXTERNAL_REDIRECT_ALLOCATIONS
    end

    private

    def allocations
      before = GC.stat(:total_allocated_objects)
      yield
      GC.stat(:total_allocated_objects) - before
    end

    # The first run of a measured line allocates a harness object, so the window is repeated and the last run is kept.
    def measure_allocations(&)
      WARMUP_RUNS.times(&)
      Array.new(ALLOCATION_WINDOWS) { allocations(&) }.last
    end

    def bind(env_name)
      RedirectShop.bind_app(Boto::ProjectContext.new(name: "redirect", env_name: env_name, env: nil))
    end

    def app_for(env_name, extensions: [])
      bind(env_name)
      Boto::App.new(namespace: RedirectShop, env_name: env_name, error_output: StringIO.new, extensions: extensions)
    end

    def env_for(path) = Rack::MockRequest.env_for(path)
  end
end
