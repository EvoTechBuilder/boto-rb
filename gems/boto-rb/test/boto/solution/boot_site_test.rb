# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"
require "rack/mock"
require "support/fake_template_gem"

# A frontend with config/plugins.rb is built as an app without endpoints whose fallback is its dist/.
class Boto::BootSiteTest < Minitest::Test
  GATEWAY_SOURCE = <<~RUBY
    Boto::Template.define :edge do |t|
      t.folder "apps"
      t.http true
      t.mounts_refs true
    end
  RUBY
  ENV_NAME = "test"
  HEALTH_PLUGINS = "Boto::Plugin.configure { |plugin| plugin.use :health }\n"
  TELEMETRY_PLUGINS = <<~RUBY
    Boto::Plugin.configure do |plugin|
      plugin.use :health
      plugin.use Boto::BootSiteTest::Telemetry
    end
  RUBY
  RACK_PLUGINS = <<~RUBY
    Boto::Plugin.configure do |plugin|
      plugin.use :health
      plugin.rack Rack::ETag
    end
  RUBY
  ETAG_HEADER = "etag"
  META = "fake-meta"
  INDEX = "<html><head></head><body>painel</body></html>"

  # Declares the plugin the boot asks for the browser meta; the name :telemetry comes from the class name.
  class Telemetry < Boto::Plugin
    def browser_meta(base:) = "#{META}#{base}"
  end

  def setup
    @template_gem = FakeTemplateGem.new
    @template_gem.write("edge", GATEWAY_SOURCE)
    @template_gem.activate
    @root = Dir.mktmpdir("boto-site")
    FileUtils.mkdir_p(File.join(@root, "apps"))
    write("Botofile", <<~BOTOFILE)
      solution "shop"
      project "painel", template: :spa
      project "borda", template: :edge, refs: %w[painel]
    BOTOFILE
  end

  def teardown
    @boot&.shutdown
    @template_gem.cleanup
    FileUtils.remove_entry(@root)
  end

  def test_site_answers_the_index_on_root_and_on_spa_paths
    write_spa
    app = build_app("painel")

    root = Rack::MockRequest.new(app).get("/")
    spa_path = Rack::MockRequest.new(app).get("/pedidos/42")

    assert_equal [200, 200], [root.status, spa_path.status]
    assert_includes spa_path.body, "painel"
  end

  def test_site_injects_the_telemetry_meta
    write_spa
    body = Rack::MockRequest.new(build_app("painel")).get("/").body

    assert_includes body, META
  end

  def test_health_plugin_of_the_site_answers_before_the_fallback
    write_spa
    response = Rack::MockRequest.new(build_app("painel")).get("/health/live")

    assert_equal 200, response.status
    refute_includes response.body, "painel"
  end

  def test_site_without_telemetry_plugin_has_no_meta
    write_spa(plugins: HEALTH_PLUGINS)
    body = Rack::MockRequest.new(build_app("painel")).get("/").body

    assert_includes body, "painel"
    refute_includes body, "boto-telemetry"
  end

  def test_missing_dist_is_a_boot_error
    write_spa(dist: false)

    error = assert_raises(Boto::App::BootError) { build_app("painel") }
    assert_match(/dist directory not found/, error.message)
  end

  def test_spa_without_plugins_file_is_not_built_as_a_site
    write_spa(plugins: nil)
    response = Rack::MockRequest.new(build_app("painel")).get("/")

    assert_equal 404, response.status
  end

  def test_site_applies_the_rack_middlewares_declared_in_its_plugins
    write_spa(plugins: RACK_PLUGINS)
    response = Rack::MockRequest.new(build_app("painel")).get("/")

    refute_nil response.headers[ETAG_HEADER]
    assert_includes response.body, "painel"
  end

  def test_gateway_referencing_the_spa_keeps_the_frontend_url
    write_spa
    build_boot(ports: { "painel" => 5173 })
    app = @boot.app("borda", env_name: ENV_NAME)

    assert_empty app.services
    assert_equal({ "painel" => "http://127.0.0.1:5173" }, app.frontends)
  end

  private

  def write_spa(plugins: TELEMETRY_PLUGINS, dist: true)
    write("apps/painel/config/plugins.rb", plugins) if plugins
    write("apps/painel/dist/index.html", INDEX) if dist
  end

  def build_app(name)
    build_boot.app(name, env_name: ENV_NAME)
  end

  def build_boot(ports: {})
    @boot = Boto::Boot.new(Boto::Botofile.load(File.join(@root, "Botofile")), root: @root, env: {},
                                                                              ports: ports, warn_output: StringIO.new)
  end

  def write(path, content)
    full = File.join(@root, path)
    FileUtils.mkdir_p(File.dirname(full))
    File.write(full, content)
  end
end
