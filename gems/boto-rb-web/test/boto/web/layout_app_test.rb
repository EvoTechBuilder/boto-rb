# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "support/app/endpoints/counter"
require "support/app/views/counter"
require "support/app/endpoints/admin_panel"
require "support/app/views/admin_panel"
require "support/app/endpoints/bare"
require "support/app/views/bare"
require "support/app_layout"

# The layouts, boto_head, app.css and the hooks inside a real Boto::App.
class Boto::Web::LayoutAppTest < Minitest::Test
  SECRET = "0123456789abcdef0123456789abcdef-web-layout-app"
  TOKEN = "alpha"
  ENV_HASH = { "BOTO_SECRET_KEY" => SECRET }.freeze
  BEARER = { "HTTP_AUTHORIZATION" => "Bearer #{TOKEN}" }.freeze
  BROWSER = { "HTTP_ACCEPT" => "text/html" }.freeze

  def test_a_page_is_wrapped_in_the_project_application_layout
    html = get("/counter", BEARER.merge(BROWSER)).body

    assert_includes html, "<title>WebAppProject</title>"
    assert_includes html, %(<body>\n<boto-view data-component="WebAppProject::Views::Counter")
  end

  def test_a_view_asks_for_its_layout_and_its_title
    html = get("/admin", BEARER.merge(BROWSER)).body

    assert_includes html, %(<body class="admin">)
    assert_includes html, "<title>Painel</title>"
  end

  def test_a_view_with_layout_false_is_the_page_alone
    html = get("/bare", BEARER.merge(BROWSER)).body

    assert html.start_with?("<boto-view ")
    refute_includes html, "<!DOCTYPE html>"
  end

  def test_the_page_loads_the_project_stylesheet_and_the_boot_script
    html = get("/counter", BEARER.merge(BROWSER)).body

    assert_includes html, %(href="/boto-web/app.css")
    assert_includes html, %(src="/boto-web/boot.js")
  end

  def test_app_css_serves_the_project_stylesheet_and_the_scoped_css_of_the_views
    response = get("/boto-web/app.css")
    scope = Boto::Web::ScopedCss.scope_id(WebAppProject::Views::AdminPanel)

    assert_equal 200, response.status
    assert_equal "text/css; charset=utf-8", response.headers["content-type"]
    assert_includes response.body, "body { margin: 0; }"
    assert_includes response.body, "data-#{scope}"
  end

  def test_a_hook_of_the_project_is_served_as_javascript
    response = get("/boto-web/hooks/chart.js")

    assert_equal 200, response.status
    assert_equal "text/javascript; charset=utf-8", response.headers["content-type"]
    assert_equal File.read(File.join(WebAppLayout::DIR, "assets/hooks/chart.js")), response.body
  end

  def test_a_missing_hook_or_a_name_that_leaves_the_folder_is_not_found
    assert_equal 404, get("/boto-web/hooks/missing.js").status
    assert_equal 404, get("/boto-web/hooks/..%2Fcounter.js").status
  end

  def test_the_layout_links_a_project_asset_with_its_digest
    html = get("/counter", BEARER.merge(BROWSER)).body

    assert_includes html, %(href="/boto-web/assets/logo.svg?v=)
  end

  def test_the_asset_path_carries_the_script_name_of_the_request
    html = get("/counter", BEARER.merge(BROWSER).merge("SCRIPT_NAME" => "/storefront")).body

    assert_includes html, %(href="/storefront/boto-web/assets/logo.svg?v=)
  end

  def test_a_project_asset_is_served_with_its_content_type
    response = get("/boto-web/assets/logo.svg")

    assert_equal 200, response.status
    assert_equal "image/svg+xml", response.headers["content-type"]
  end

  def test_the_hooks_and_the_runtime_files_still_answer_next_to_the_assets
    assert_equal 200, get("/boto-web/hooks/chart.js").status
    assert_equal 200, get("/boto-web/boot.js").status
  end

  # The fixture's templates, with no _layouts folder.
  WITHOUT_LAYOUTS = Struct.new(:layout) do
    def template_path_for(source) = layout.template_path_for(source)
    def layouts_root = nil
  end.new(WebAppLayout::LAYOUT)

  def test_boot_refuses_a_view_whose_layout_the_project_lacks
    assert_raises(Boto::Web::Layouts::Error) do
      Boto::Web::Runtime.build(namespace: WebAppProject, env: ENV_HASH, environment: "test", options: {},
                               layout: WITHOUT_LAYOUTS)
    end
  end

  private

  def get(path, headers = {}) = Rack::MockRequest.new(app).get(path, headers)

  def app
    @app ||= Boto::App.new(namespace: WebAppProject, plugins: [auth], env_name: "test", env: ENV_HASH,
                           error_output: StringIO.new, extensions: [Boto::Web::AppExtension.new],
                           extension_options: { web: {} }, project_layout: WebAppLayout::LAYOUT)
  end

  def auth = Boto::Plugins::Auth.new(env_name: "test", strategy: :bearer, tokens: [TOKEN])
end
