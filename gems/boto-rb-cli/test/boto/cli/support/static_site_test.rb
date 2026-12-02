# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "rack/mock_request"
require "tmpdir"

class Boto::CLI::StaticSiteTest < Minitest::Test
  INDEX_HTML = "<!doctype html><title>app</title>"
  SCRIPT = "console.log(1)"
  SECRET = "outside dist"

  def setup
    @root = Dir.mktmpdir
    @dist = File.join(@root, "dist")
    FileUtils.mkdir_p(File.join(@dist, "assets"))
    write("index.html", INDEX_HTML)
    write("assets/app.js", SCRIPT)
    write("robots.txt", "User-agent: *")
    write(".env", "SECRET=1")
    write("assets/.hidden", "hidden")
    write("../secret.txt", SECRET)
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_serves_existing_file
    status, _headers, body = get("/robots.txt")

    assert_equal 200, status
    assert_equal "User-agent: *", body
  end

  def test_assets_get_long_immutable_cache
    status, headers, body = get("/assets/app.js")

    assert_equal 200, status
    assert_equal SCRIPT, body
    assert_equal "public, max-age=31536000, immutable", headers["cache-control"]
  end

  def test_index_is_served_with_no_cache
    status, headers, body = get("/")

    assert_equal 200, status
    assert_equal INDEX_HTML, body
    assert_equal "no-cache", headers["cache-control"]
    assert_equal INDEX_HTML.bytesize.to_s, headers["content-length"]
  end

  def test_index_file_is_served_with_no_cache
    status, headers, body = get("/index.html")

    assert_equal 200, status
    assert_equal INDEX_HTML, body
    assert_equal "no-cache", headers["cache-control"]
  end

  def test_index_is_read_at_boot
    site = build_site
    write("index.html", "changed")

    assert_equal INDEX_HTML, body_of(site, "/")
  end

  def test_extensionless_unknown_path_falls_back_to_index
    status, _headers, body = get("/pedidos/42")

    assert_equal 200, status
    assert_equal INDEX_HTML, body
  end

  def test_unknown_path_with_extension_is_not_found
    assert_equal 404, get("/missing.js").first
    assert_equal 404, get("/assets/missing.js").first
  end

  def test_dotfiles_are_not_found
    assert_equal 404, get("/.env").first
    assert_equal 404, get("/assets/.hidden").first
    assert_equal 404, get("/.well-known/security.txt").first
  end

  def test_parent_directory_is_refused
    refute_includes get("/../secret.txt").last, SECRET
    refute_includes get("/%2e%2e/secret.txt").last, SECRET
    refute_includes get("/assets/%2e%2e/%2e%2e/secret.txt").last, SECRET
  end

  def test_parent_directory_is_not_found
    assert_equal 404, get("/../secret.txt").first
    assert_equal 404, get("/assets/%2e%2e/%2e%2e/secret.txt").first
  end

  def test_null_byte_is_not_found
    assert_equal 404, get("/robots.txt%00.html").first
  end

  def test_base_strips_prefix
    site = build_site(base: "/app")

    assert_equal INDEX_HTML, body_of(site, "/app/")
    assert_equal INDEX_HTML, body_of(site, "/app")
    assert_equal SCRIPT, body_of(site, "/app/assets/app.js")
    assert_equal 404, status_of(site, "/assets/app.js")
    assert_equal 404, status_of(site, "/apple")
  end

  def test_head_returns_headers_without_body
    status, headers, body = head("/assets/app.js")

    assert_equal 200, status
    assert_equal "public, max-age=31536000, immutable", headers["cache-control"]
    assert_equal "", body
  end

  def test_head_on_index_returns_headers_without_body
    status, headers, body = head("/")

    assert_equal 200, status
    assert_equal INDEX_HTML.bytesize.to_s, headers["content-length"]
    assert_equal "", body
  end

  def test_other_methods_are_not_allowed
    response = Rack::MockRequest.new(build_site).post("/")

    assert_equal 405, response.status
  end

  def test_missing_dist_fails_at_boot
    error = assert_raises(Boto::CLI::Error) { Boto::CLI::StaticSite.new(File.join(@root, "nope")) }

    assert_includes error.message, "dist directory not found"
  end

  def test_missing_index_fails_at_boot
    FileUtils.rm(File.join(@dist, "index.html"))

    error = assert_raises(Boto::CLI::Error) { build_site }

    assert_includes error.message, "index.html not found"
  end

  private

  def build_site(base: "/")
    Boto::CLI::StaticSite.new(@dist, base: base)
  end

  def write(relative, content)
    File.write(File.join(@dist, relative), content)
  end

  def get(path, site = build_site)
    Rack::MockRequest.new(site).get(path)
      .then { |response| [response.status, response.headers, response.body] }
  end

  def head(path, site = build_site)
    Rack::MockRequest.new(site).request("HEAD", path)
      .then { |response| [response.status, response.headers, response.body] }
  end

  def body_of(site, path)
    get(path, site)[2]
  end

  def status_of(site, path)
    get(path, site).first
  end
end
