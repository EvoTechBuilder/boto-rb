# frozen_string_literal: true

require "test_helper"

class GatewayTemplateTest < Minitest::Test
  def setup
    Boto::Templates.reset!
    @files = Boto::Templates.fetch(:gateway).files
  end

  def test_registers_the_template
    assert Boto::Templates.key?(:gateway)

    template = Boto::Templates.fetch(:gateway)
    assert_equal "apps", template.folder
    assert_equal true, template.http
    assert_equal true, template.mounts_refs
  end

  def test_ships_the_dockerfile_the_gateway_is_published_with
    assert File.file?(File.join(@files, "Dockerfile.erb"))
  end

  def test_production_plugins_hold_the_panel_auth
    source = File.read(production_plugins)

    assert_includes source, "plugin.use :auth, strategy: :basic"
    assert_includes source, "BOTO_MONITOR_TOKEN"
  end

  def test_production_plugins_are_valid_ruby
    assert RubyVM::InstructionSequence.compile_file(production_plugins)
  end

  private

  def production_plugins = File.join(@files, "config", "environments", "production", "plugins.rb")
end
