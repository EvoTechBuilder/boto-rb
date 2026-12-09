# frozen_string_literal: true

require "test_helper"
require "support/app_layout"
require "support/app/endpoints/counter"
require "support/app/views/counter"
require "support/app/endpoints/admin_panel"
require "support/app/views/admin_panel"
require "support/app/endpoints/bare"
require "support/app/views/bare"

class Boto::Web::LayoutsTest < Minitest::Test
  Layouts = Boto::Web::Layouts
  Template = Boto::Web::Layouts::Template
  Head = Boto::Web::Head
  PROJECT_LAYOUTS = File.join(WebAppLayout::DIR, "views/_layouts")
  ASSET_PATH = ->(name) { "/assets/#{name}" }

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

  def render(layouts, name, title: "Contador", html: "<p>x</p>")
    context = layouts.context(title:, head: Head.html(script_name: ""), asset_path: ASSET_PATH)
    layouts.render(name, context, html)
  end
end
