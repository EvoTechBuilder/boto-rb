# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

class ProjectAssetsTest < Minitest::Test
  ProjectAssets = Boto::Web::ProjectAssets
  IMMUTABLE = "public, max-age=31536000, immutable"

  def setup
    @dir = Dir.mktmpdir
    @stamps = Hash.new { Time.at(1) }
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def test_loads_the_known_extensions
    %w[a.svg b.png c.jpg d.jpeg e.gif f.webp g.avif h.ico i.woff2].each { write(it, "x") }

    %w[a.svg b.png c.jpg d.jpeg e.gif f.webp g.avif h.ico i.woff2].each do |name|
      assert_equal 200, assets.call(env(name)).first, name
    end
  end

  def test_refuses_other_names
    write("notes.txt", "x")
    write("code.rb", "x")
    write("a.b.png", "x")
    write("Logo.png", "x")

    %w[notes.txt code.rb a.b.png Logo.png].each do |name|
      assert_equal 404, assets.call(env(name)).first, name
    end
  end

  def test_ignores_subfolders_and_application_css
    FileUtils.mkdir_p(File.join(@dir, "icons.png"))
    write("application.css", "a{}")

    assert_equal 404, assets.call(env("icons.png")).first
    assert_equal 404, assets.call(env("application.css")).first
  end

  def test_a_missing_folder_has_no_assets
    assets = ProjectAssets.new(directory: File.join(@dir, "absent"))

    assert_equal 404, assets.call(env("logo.png")).first
  end

  def test_a_nil_directory_has_no_assets
    assets = ProjectAssets.new(directory: nil)

    assert_equal 404, assets.call(env("logo.png")).first
    assert_raises(Boto::Web::MissingAssetError) { assets.path("logo.png", script_name: "") }
  end

  def test_a_file_over_two_mebibytes_raises
    write("big.png", "x" * ((2 * 1024 * 1024) + 1))

    error = assert_raises(ProjectAssets::TooLargeError) { assets }

    assert_includes error.message, "big.png"
    assert_includes error.message, (2 * 1024 * 1024).to_s
  end

  def test_serves_the_file_with_its_content_type_and_nosniff
    write("logo.png", "png-bytes")

    status, headers, body = assets.call(env("logo.png"))

    assert_equal 200, status
    assert_equal "image/png", headers["content-type"]
    assert_equal "nosniff", headers["x-content-type-options"]
    assert_equal ["png-bytes"], body
    assert_predicate body.first, :frozen?
  end

  def test_a_name_not_loaded_is_not_found
    assert_equal 404, assets.call(env("missing.png")).first
  end

  def test_a_name_outside_the_pattern_is_not_found
    write("logo.png", "x")

    assert_equal 404, assets.call(env("../logo.png")).first
  end

  def test_the_digest_in_the_query_is_immutable
    write("logo.png", "x")
    query = "v=#{digest('x')}"

    _, headers, = assets.call(env("logo.png", query))

    assert_equal IMMUTABLE, headers["cache-control"]
  end

  def test_no_query_or_a_wrong_digest_is_revalidated
    write("logo.png", "x")

    _, bare_headers, = assets.call(env("logo.png"))
    _, wrong_headers, = assets.call(env("logo.png", "v=0000"))

    assert_equal "no-cache", bare_headers["cache-control"]
    assert_equal "no-cache", wrong_headers["cache-control"]
  end

  def test_only_svg_has_the_content_security_policy
    write("logo.svg", "<svg/>")
    write("logo.png", "x")

    _, svg_headers, = assets.call(env("logo.svg"))
    _, png_headers, = assets.call(env("logo.png"))

    assert_equal ProjectAssets::SVG_CSP, svg_headers["content-security-policy"]
    refute png_headers.key?("content-security-policy")
  end

  def test_path_carries_the_digest
    write("logo.png", "x")

    assert_equal "/boto-web/assets/logo.png?v=#{digest('x')}", assets.path("logo.png", script_name: "")
  end

  def test_path_under_a_script_name
    write("logo.png", "x")

    assert_equal "/storefront/boto-web/assets/logo.png?v=#{digest('x')}",
                 assets.path("logo.png", script_name: "/storefront")
  end

  def test_path_of_a_name_not_loaded_raises
    error = assert_raises(Boto::Web::MissingAssetError) { assets.path("nope.png", script_name: "") }

    assert_includes error.message, "nope.png"
    assert_includes error.message, @dir
  end

  def test_reload_serves_a_changed_file_with_its_new_digest
    write("logo.png", "one")
    project = assets(reload: true)

    write("logo.png", "two", stamp: 2)

    assert_equal digest("two"), project.path("logo.png", script_name: "")[/v=(\w+)/, 1]
    assert_equal ["two"], project.call(env("logo.png")).last
  end

  def test_reload_shows_a_new_file_and_drops_a_removed_one
    write("old.png", "x")
    project = assets(reload: true)

    write("new.png", "y")
    FileUtils.rm(File.join(@dir, "old.png"))

    assert_equal 200, project.call(env("new.png")).first
    assert_equal 404, project.call(env("old.png")).first
  end

  def test_without_reload_nothing_changes
    write("logo.png", "one")
    project = assets

    write("logo.png", "two", stamp: 2)
    write("new.png", "y")

    assert_equal digest("one"), project.path("logo.png", script_name: "")[/v=(\w+)/, 1]
    assert_equal 404, project.call(env("new.png")).first
  end

  private

  def write(name, content, stamp: 1)
    path = File.join(@dir, name)
    File.binwrite(path, content)
    @stamps[path] = Time.at(stamp)
  end

  def assets(reload: false)
    ProjectAssets.new(directory: @dir, reload:, mtime: ->(path) { @stamps[path] })
  end

  def digest(content) = Digest::SHA256.hexdigest(content)[0, ProjectAssets::DIGEST_SIZE]

  def env(name, query = "") = { Boto::App::PATH_PARAMS_KEY => { name: }, "QUERY_STRING" => query }
end
