# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "support/app/endpoints/counter"
require "support/app/views/counter"
require "support/app_layout"
require "support/kit_helper"

# The kit's hooks and CSS inside a real Boto::App, with the kits of the project given by the extension.
class Boto::Web::KitAppTest < Minitest::Test
  include KitHelper

  ENV_HASH = { "BOTO_SECRET_KEY" => "0123456789abcdef0123456789abcdef-web-kit-app" }.freeze
  AUTOSIZE = File.join(KitHelper::TESTKIT_ROOT, "src/assets/hooks/autosize.js")

  def test_a_kit_hook_is_served_under_the_kit_name
    response = get("/boto-web/hooks/testkit/autosize.js", with_kits)

    assert_equal 200, response.status
    assert_equal "text/javascript; charset=utf-8", response.headers["content-type"]
    assert_equal File.read(AUTOSIZE), response.body
  end

  def test_a_project_hook_name_does_not_reach_a_kit_hook
    assert_equal 404, get("/boto-web/hooks/autosize.js", with_kits).status
  end

  def test_an_unknown_kit_is_not_found
    assert_equal 404, get("/boto-web/hooks/nokit/autosize.js", with_kits).status
  end

  def test_the_project_stylesheet_starts_with_the_kit_css
    css = get("/boto-web/app.css", with_kits).body

    assert css.start_with?(File.read(testkit_kit.app_css, encoding: Encoding::UTF_8))
    assert_includes css, ".tk-card"
  end

  def test_a_project_without_kits_has_no_kit_hook_route
    assert_equal 404, get("/boto-web/hooks/testkit/autosize.js", without_kits).status
    refute_includes get("/boto-web/app.css", without_kits).body, ".tk-card"
  end

  private

  def with_kits = { kits: ->(_layout) { mount_testkit } }
  def without_kits = { kits: ->(_layout) { [] } }

  # The fixture's endpoints skip :auth, so the app needs the plugin; the token is never sent.
  def auth = Boto::Plugins::Auth.new(env_name: "test", strategy: :bearer, tokens: ["alpha"])

  def get(path, kits)
    app = Boto::App.new(namespace: WebAppProject, plugins: [auth], env_name: "test", env: ENV_HASH,
                        error_output: StringIO.new, extensions: [Boto::Web::AppExtension.new(**kits)],
                        extension_options: { web: {} }, project_layout: WebAppLayout::LAYOUT)
    Rack::MockRequest.new(app).get(path)
  end
end
