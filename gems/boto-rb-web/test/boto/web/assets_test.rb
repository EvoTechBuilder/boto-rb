# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "open3"
require "rbconfig"
require "stringio"
require "support/app/endpoints/counter"
require "support/app/views/counter"
require "support/app/components/badge"
require "support/app_layout"

# /boto-web/ inside a real Boto::App: the runtime, the stylesheet and the module of each component of the registry.
class Boto::Web::AssetsTest < Minitest::Test
  SECRET = "0123456789abcdef0123456789abcdef-web-assets"
  COMMENT_LINE = %r{\A\s*//}
  BUNDLE = File.expand_path("../../../assets/boto-web", __dir__)

  def test_runtime_script_is_served_as_javascript_without_its_comment_lines
    response = get("/boto-web/runtime/runtime.js")
    body = response.body

    assert_equal 200, response.status
    assert_equal "text/javascript; charset=utf-8", response.headers["content-type"]
    assert_empty body.split("\n").grep(COMMENT_LINE)
    assert_equal served_source("runtime/runtime.js"), body
    assert_operator body.bytesize, :<, File.read(File.join(BUNDLE, "runtime/runtime.js")).bytesize
  end

  # The runtime has accents, and a process under LANG=C reads files as US-ASCII: the read must not depend on the locale.
  def test_runtime_with_accents_is_read_as_utf8_under_a_us_ascii_locale
    script = "print Boto::Web::Assets.new(modules: {}).send(:read, 'net/sse.js', 'js').encoding.name"
    load_path = $LOAD_PATH.flat_map { ["-I", it] } # the child cannot count on RUBYOPT carrying bundler/setup
    out, status = Open3.capture2e(RbConfig.ruby, "-E", "US-ASCII", *load_path, "-r", "boto/web", "-e", script)

    assert_predicate status, :success?, out
    assert_equal "UTF-8", out
  end

  def test_stylesheet_is_served_untouched
    response = get("/boto-web/boto-web.css")

    assert_equal 200, response.status
    assert_equal "text/css; charset=utf-8", response.headers["content-type"]
    assert_equal File.read(File.join(BUNDLE, "boto-web.css")), response.body
  end

  def test_a_name_with_dots_or_encoded_separators_is_not_a_file
    assert_equal 404, get("/boto-web/..%2Fapp.rb").status
    assert_equal 404, get("/boto-web/..").status
    assert_equal 404, get("/boto-web/missing.js").status
  end

  def test_a_file_in_a_known_folder_is_served
    response = get("/boto-web/dom/morph.js")

    assert_equal 200, response.status
    assert_equal "text/javascript; charset=utf-8", response.headers["content-type"]
  end

  def test_a_path_outside_the_known_folders_is_not_a_file
    assert_equal 404, get("/boto-web/dom/../boot.js").status
    assert_equal 404, get("/boto-web/x/y/z.js").status
    assert_equal 404, get("/boto-web/runtime/dom/morph.js").status
  end

  def test_component_module_is_served_by_its_class_name
    response = get("/boto-web/components/WebAppProject--Components--Badge.js")

    assert_equal 200, response.status
    assert_equal "text/javascript; charset=utf-8", response.headers["content-type"]
    assert_includes response.body, "export const render"
  end

  def test_a_class_outside_the_registry_has_no_module
    assert_equal 404, get("/boto-web/components/Kernel.js").status
    assert_equal 404, get("/boto-web/components/WebAppProject--Components--Badge").status
  end

  def test_a_view_has_its_module_too
    assert_equal 200, get("/boto-web/components/WebAppProject--Views--Counter.js").status
  end

  private

  # The same rule the browser measurement uses: the lines that are only a comment are not served.
  def served_source(name)
    File.read(File.join(BUNDLE, name)).split("\n").reject { COMMENT_LINE.match?(it) }.join("\n")
  end

  def get(path)
    Rack::MockRequest.new(app).get(path)
  end

  def app
    @app ||= Boto::App.new(namespace: WebAppProject, plugins: [auth], env_name: "test",
                           env: { "BOTO_SECRET_KEY" => SECRET }, error_output: StringIO.new,
                           extensions: [Boto::Web::AppExtension.new], extension_options: { web: {} },
                           project_layout: WebAppLayout::LAYOUT)
  end

  # The Open view skips :auth, so the project must enable it (the boot refuses a skip of a plugin it lacks).
  def auth
    Boto::Plugins::Auth.new(env_name: "test", strategy: :bearer, tokens: ["alpha"])
  end
end
