# frozen_string_literal: true

require "test_helper"
require "boto/security"

class Boto::CLI::PluginGemsTest < Minitest::Test
  class LocalPlugin < Boto::Plugin; end

  def test_plugin_from_boto_rb_is_named_after_boto_rb
    assert_equal "boto-rb", Boto::CLI::Gemfiles::PluginGems.gem_name(Boto::Plugins::Health)
  end

  def test_plugin_from_security_gem_is_named_after_that_gem
    assert_equal "boto-rb-security", Boto::CLI::Gemfiles::PluginGems.gem_name(Boto::Plugins::Cors)
  end

  def test_class_defined_outside_any_gem_has_no_gem
    assert_nil Boto::CLI::Gemfiles::PluginGems.gem_name(LocalPlugin)
  end

  def test_anonymous_class_has_no_gem
    assert_nil Boto::CLI::Gemfiles::PluginGems.gem_name(Class.new(Boto::Plugin))
  end
end
