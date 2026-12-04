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

  # The gateway only routes: the monitor and its auth live in the management ui, so no production plugins ship.
  def test_ships_no_production_plugins
    refute File.exist?(File.join(@files, "config", "environments", "production", "plugins.rb"))
  end
end
