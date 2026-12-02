# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"
require "support/fake_template_gem"

# A template with mounts_refs true gets the apps of its HTTP refs in the same process.
class Boto::BootGatewayTest < Minitest::Test
  GATEWAY_SOURCE = <<~RUBY
    Boto::Template.define :edge do |t|
      t.folder "apps"
      t.http true
      t.mounts_refs true
    end
  RUBY

  ENV_NAME = "test"

  def setup
    @template_gem = FakeTemplateGem.new
    @template_gem.write("edge", GATEWAY_SOURCE)
    @template_gem.activate
    @root = Dir.mktmpdir("boto-gateway")
    FileUtils.mkdir_p(%w[apps libs].map { File.join(@root, _1) })
    FileUtils.mkdir_p(File.join(@root, "apps/painel"))
    write("apps/catalogo/config/app.rb", "Boto.configure { |app| }\n")
    write("apps/pedidos/config/app.rb", "Boto.configure { |app| }\n")
    write("libs/dominio/config/app.rb", "Boto.configure { |app| }\n")
  end

  def teardown
    @boot&.shutdown
    @template_gem.cleanup
    FileUtils.remove_entry(@root)
  end

  def test_gateway_app_carries_the_apps_of_its_http_refs
    boot_with_refs(%w[catalogo pedidos])
    app = @boot.app("borda", env_name: ENV_NAME)

    assert_equal %w[catalogo pedidos], app.services.keys
    assert(app.services.values.all? { _1.is_a?(Boto::App) })
  end

  def test_app_of_a_ref_is_not_mounted_twice
    boot_with_refs(%w[catalogo])
    app = @boot.app("borda", env_name: ENV_NAME)

    assert_same app.services["catalogo"], @boot.app("catalogo", env_name: ENV_NAME)
  end

  def test_gateway_mounts_http_refs_as_services_and_frontend_refs_as_urls
    boot_with_refs(%w[catalogo painel], ports: { "painel" => 5173 })
    app = @boot.app("borda", env_name: ENV_NAME)

    assert_equal %w[catalogo], app.services.keys
    assert_equal({ "painel" => "http://127.0.0.1:5173" }, app.frontends)
    assert_predicate app.frontends, :frozen?
  end

  def test_frontend_without_a_port_is_left_out_of_frontends
    boot_with_refs(%w[painel])
    app = @boot.app("borda", env_name: ENV_NAME)

    assert_empty app.frontends
    assert_empty app.services
  end

  def test_app_without_refs_has_no_frontends
    boot_with_refs(%w[catalogo], ports: { "painel" => 5173 })

    assert_empty @boot.app("catalogo", env_name: ENV_NAME).frontends
  end

  def test_ref_to_a_non_http_project_is_a_boot_error
    boot_with_refs(%w[dominio])

    error = assert_raises(Boto::App::BootError) { @boot.app("borda", env_name: ENV_NAME) }
    assert_equal 'edge borda: ref "dominio" is not an HTTP project', error.message
  end

  private

  def boot_with_refs(refs, ports: {})
    write("Botofile", <<~BOTOFILE)
      solution "shop"
      project "catalogo", template: :webapi
      project "pedidos", template: :webapi
      project "painel", template: :spa
      project "dominio", template: :library
      project "borda", template: :edge, refs: #{refs.inspect}
    BOTOFILE
    @boot = Boto::Boot.new(Boto::Botofile.load(File.join(@root, "Botofile")), root: @root, env: {},
                                                                              ports: ports, warn_output: StringIO.new)
  end

  def write(path, content)
    full = File.join(@root, path)
    FileUtils.mkdir_p(File.dirname(full))
    File.write(full, content)
  end
end
