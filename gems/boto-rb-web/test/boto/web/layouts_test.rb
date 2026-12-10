# frozen_string_literal: true

require "test_helper"
require "support/app_layout"
require "support/app/endpoints/counter"
require "support/app/views/counter"
require "support/app/endpoints/admin_panel"
require "support/app/views/admin_panel"
require "support/app/endpoints/bare"
require "support/app/views/bare"
require "support/dispatch/badge"
require "cgi"
require "rack/mock"

class Boto::Web::LayoutsTest < Minitest::Test
  Layouts = Boto::Web::Layouts
  Template = Boto::Web::Layouts::Template
  Head = Boto::Web::Head
  PROJECT_LAYOUTS = File.join(WebAppLayout::DIR, "views/_layouts")
  ASSET_PATH = ->(name) { "/assets/#{name}" }
  Invoker = Struct.new(:cookies, :csrf_token)
  KEY = Boto::Web::SecretKey.subkey(:snapshot, secret: "0123456789abcdef0123456789abcdef-layouts")
  REGISTRY = Boto::Web::Registry.new(components: [DispatchBadge])
  SNAPSHOT = Boto::Web::Snapshot.new(key: KEY, ttl: 3600)
  RENDERER = Boto::Web::Renderer.new(snapshot: SNAPSHOT, registry: REGISTRY)

  def test_a_layout_without_components_compiles_to_the_same_code
    source = %(<header><p>Oi</p></header><%== yield %>)

    assert_equal Template.compile(source).code, Template.compile(source, registry: REGISTRY).code
  end

  def test_a_component_tag_renders_the_component_with_its_literal_inputs
    html = render_layout(%(<dispatch-badge count="3"></dispatch-badge>))

    assert_includes html, %(data-component="DispatchBadge")
    assert_includes html, %(data-path="dispatch-badge:0")
    assert_includes html, %(data-layout="")
    assert_equal 3, SNAPSHOT.load(snapshot_of(html), component: DispatchBadge).count
  end

  def test_each_tag_of_a_selector_gets_its_own_index
    html = render_layout(%(<dispatch-badge count="1"></dispatch-badge><dispatch-badge count="2"></dispatch-badge>))

    assert_includes html, %(data-path="dispatch-badge:0")
    assert_includes html, %(data-path="dispatch-badge:1")
  end

  def test_a_tag_that_is_not_a_registered_component_stays_as_it_is
    assert_equal %(<kitchen-nope title="x"></kitchen-nope>), render_layout(%(<kitchen-nope title="x"></kitchen-nope>))
  end

  def test_an_erb_attribute_of_a_component_tag_is_refused_at_boot
    assert_raises(Layouts::Error) do
      Template.compile(%(<dispatch-badge count="<%= 3 %>"></dispatch-badge>), registry: REGISTRY)
    end
  end

  def test_an_unquoted_attribute_of_a_component_tag_is_refused_at_boot
    assert_raises(Layouts::Error) { Template.compile(%(<dispatch-badge count=3></dispatch-badge>), registry: REGISTRY) }
  end

  def test_tag_names_are_the_selectors_each_layout_renders
    layouts = Layouts.new({ application: Template.compile(%(<dispatch-badge count="1"></dispatch-badge>) * 2,
                                                          registry: REGISTRY),
                            admin: Template.compile("<p></p>", registry: REGISTRY) }, [], REGISTRY)

    assert_equal ["dispatch-badge"], layouts.tag_names(:application)
    assert_empty layouts.tag_names(:admin)
    assert_empty layouts.tag_names(false)
  end

  def test_cookies_reads_a_cookie_of_the_request
    html = render_layout(%(<%= cookies[:kitchen_theme] %>), invoker: invoker(cookie: "kitchen_theme=dark"))

    assert_equal "dark", html
  end

  def test_cookies_refuses_the_session_cookie
    error = assert_raises(ArgumentError) do
      render_layout(%(<%= cookies[:_shop_session] %>),
                    invoker: invoker(cookie: "_shop_session=x", session: "_shop_session"))
    end

    assert_includes error.message, "_shop_session is the session cookie"
  end

  def test_a_cookie_value_is_escaped_in_the_layout
    html = render_layout(%(<%= cookies[:kitchen_theme] %>), invoker: invoker(cookie: "kitchen_theme=%3Cb%3E"))

    assert_equal "&lt;b&gt;", html
  end

  def test_cookies_and_csrf_token_are_empty_without_an_invoker
    context = context_for(nil)

    assert_nil context.cookies[:kitchen_theme]
    assert_nil context.csrf_token
  end

  def test_csrf_token_is_the_one_of_the_invoker
    assert_equal "tok", context_for(invoker(csrf: "tok")).csrf_token
  end

  def test_the_project_layout_wraps_the_page_with_its_title_and_boto_head
    html = render(Layouts.load(dir: PROJECT_LAYOUTS), :application, html: "<p>Oi</p>")

    assert_includes html, "<title>Contador</title>"
    assert_includes html, "<body>\n<p>Oi</p>\n</body>"
    assert_includes html, %(href="/boto-web/app.css")
  end

  def test_a_named_layout_is_the_one_the_view_asks_for
    html = render(Layouts.load(dir: PROJECT_LAYOUTS), :admin)

    assert_includes html, %(<body class="admin">)
    refute_includes html, "<body>\n"
  end

  def test_layout_false_gives_the_page_alone
    assert_equal "<p>Solta</p>", render(Layouts.load(dir: PROJECT_LAYOUTS), false, html: "<p>Solta</p>")
  end

  def test_the_title_is_escaped_and_the_page_is_not
    layouts = Layouts.load(dir: PROJECT_LAYOUTS)
    html = render(layouts, :application, title: "<b>Loja & Co</b>", html: "<p>raw</p>")

    assert_includes html, "<title>&lt;b&gt;Loja &amp; Co&lt;/b&gt;</title>"
    assert_includes html, "<p>raw</p>"
  end

  def test_without_a_project_layout_the_application_one_is_the_minimal_gem_layout
    html = render(Layouts.load(dir: nil), :application)

    assert_includes html, "<!DOCTYPE html>"
    assert_includes html, %(src="/boto-web/boot.js")
  end

  def test_the_templates_can_call_the_series_helpers
    layouts = Layouts.new(application: Template.compile("<%= number(1234) %>"))

    assert_equal "1.234", render(layouts, :application)
  end

  def test_rendering_again_reuses_the_context_class_and_defines_no_methods
    layouts = Layouts.load(dir: PROJECT_LAYOUTS)
    render(layouts, :application)
    context_class = layouts.context(title: "a", head: "", asset_path: ASSET_PATH).class
    methods = context_class.instance_methods(false).sort

    render(layouts, :application, title: "b")

    assert_same context_class, layouts.context(title: "b", head: "", asset_path: ASSET_PATH).class
    assert_equal methods, context_class.instance_methods(false).sort
    assert_empty layouts.context(title: "b", head: "", asset_path: ASSET_PATH).singleton_methods
  end

  def test_a_layout_asks_the_page_for_the_path_of_an_asset
    layouts = Layouts.new(application: Template.compile(%(<%= asset_path("logo.svg") %><%== yield %>)))

    assert_equal "/assets/logo.svg", render(layouts, :application, html: "")
  end

  def test_an_asset_missing_from_the_project_raises_while_rendering
    assets = Boto::Web::ProjectAssets.new(directory: File.join(WebAppLayout::DIR, "assets"))
    layouts = Layouts.new(application: Template.compile(%(<%= asset_path("nope.svg") %><%== yield %>)))
    asset_path = ->(name) { assets.path(name, script_name: "") }

    assert_raises(Boto::Web::MissingAssetError) do
      layouts.render(:application, layouts.context(title: "t", head: "", asset_path:), "")
    end
  end

  def test_check_refuses_a_view_whose_layout_the_project_does_not_have
    view = Class.new(Boto::View) { layout :missing }
    error = assert_raises(Layouts::Error) { Layouts.load(dir: PROJECT_LAYOUTS).check!([view]) }

    assert_includes error.message, "_layouts/missing.html.erb"
  end

  def test_check_accepts_the_layouts_the_views_ask_for
    views = [WebAppProject::Views::Counter, WebAppProject::Views::AdminPanel, WebAppProject::Views::Bare]

    Layouts.load(dir: PROJECT_LAYOUTS).check!(views)
  end

  private

  def render_layout(source, invoker: nil)
    layouts = Layouts.new({ application: Template.compile(source, registry: REGISTRY) }, [], REGISTRY)
    layouts.render(:application, context_for(invoker, layouts), "")
  end

  def context_for(invoker, layouts = Layouts.new({}, [], REGISTRY))
    layouts.context(title: "t", head: "", asset_path: ASSET_PATH, invoker:, renderer: RENDERER)
  end

  def invoker(cookie: "", csrf: nil, session: nil)
    env = Rack::MockRequest.env_for("/", "HTTP_COOKIE" => cookie)
    env["boto.session.cookie"] = session if session
    Invoker.new(Boto::Web::RequestCookies.new(env), csrf)
  end

  def snapshot_of(html) = CGI.unescapeHTML(html[/data-snapshot="([^"]+)"/, 1])

  def render(layouts, name, title: "Contador", html: "<p>x</p>")
    context = layouts.context(title:, head: Head.html(script_name: ""), asset_path: ASSET_PATH)
    layouts.render(name, context, html)
  end
end
