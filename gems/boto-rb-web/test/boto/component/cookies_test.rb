# frozen_string_literal: true

require "test_helper"
require "rack/mock"

class ComponentCookiesTest < Minitest::Test
  SESSION = "boto.session.cookie"

  class Lookup < Boto::Endpoint
    get "/lookup"

    def call = {}
  end

  class Banner < Boto::View
    self.endpoint = Lookup

    state :dismissed, Boto::Boolean, default: false

    def mount(_value) = self.dismissed = cookies[:banner] == "1"

    action def dismiss
      set_cookie(:banner, "1", max_age: 60)
      self.dismissed = true
    end

    action def forget = delete_cookie(:banner)
  end

  class Sessioned < Boto::Component
    state :token, String, default: ""

    action def steal = set_cookie(:"_shop_session", "x")
  end

  class Reader < Boto::Component
    state :seen, String, default: "none"

    def mount = self.seen = cookies[:lang].to_s

    action def write = set_cookie(:lang, "pt")
  end

  def test_the_view_reads_its_cookies_when_it_mounts
    env = request("banner=1")
    banner = Banner.build({}, invoker: invoker(env), params: {})

    assert banner.dismissed
  end

  def test_the_view_reads_its_cookies_in_an_action
    env = request("banner=1")
    banner = Banner.build({}, invoker: invoker(env), params: {})
    banner.dismiss

    assert_includes set_cookies(env), "banner=1"
  end

  def test_set_cookie_queues_a_set_cookie_with_the_page_defaults
    env = request("")
    Banner.build({}, invoker: invoker(env), params: {}).dismiss

    assert_includes set_cookies(env), "banner=1"
    assert_includes set_cookies(env), "max-age=60"
    assert_includes set_cookies(env), "samesite=lax"
  end

  def test_delete_cookie_expires_the_cookie
    env = request("")
    Banner.build({}, invoker: invoker(env), params: {}).forget

    assert_includes set_cookies(env), "banner=;"
  end

  def test_the_cookie_of_the_sessions_plugin_is_refused
    env = request("").merge(SESSION => "_shop_session")
    sessioned = Sessioned.build(invoker: invoker(env))

    error = assert_raises(ArgumentError) { sessioned.steal }
    assert_includes error.message, "_shop_session is the session cookie"
  end

  def test_a_component_reads_cookies_when_it_mounts
    assert_equal "pt", Reader.build(invoker: invoker(request("lang=pt"))).seen
  end

  def test_a_component_with_no_request_reads_no_cookie_and_cannot_write_one
    assert_equal "", Reader.build.seen

    error = assert_raises(ArgumentError) { Reader.build.write }
    assert_includes error.message, "set_cookie needs the request"
  end

  def test_the_page_answer_carries_the_cookies_the_view_set
    responder = Boto::Web::PageResponder.new(view: PageStub, builder: nil, runtime: FakeRuntime.new)

    status, headers, body = responder.call({}, request(""))

    assert_equal 200, status
    assert_includes body.join, "<root/>"
    assert_includes headers["set-cookie"], "theme=dark"
  end

  # The view the responder builds: its build sets a cookie through the request's invoker.
  class PageStub
    class Page
      def self.layout = :application
    end

    def self.build(_value, invoker:, params:)
      invoker.cookies.set(:theme, "dark")
      Page.new
    end

    def self.params = ->(**) { {} }
  end

  # Only what the responder asks of the runtime: the root's HTML and the layout around it.
  class FakeRuntime
    def renderer = self

    def render_root(_page, **) = "<root/>"

    def layouts = self

    def context(**) = {}

    def render(_layout, _context, html) = html

    def project_name = "Shop"
  end

  private

  def request(cookie) = Rack::MockRequest.env_for("/", "HTTP_COOKIE" => cookie)

  def invoker(env) = Boto::Web::EndpointInvoker.new(nil, env)

  def set_cookies(env) = Array(Boto::Web::PageCookies.apply(env, {})["set-cookie"]).join("\n")
end
