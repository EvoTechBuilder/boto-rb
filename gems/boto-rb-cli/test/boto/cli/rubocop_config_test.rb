# frozen_string_literal: true

require "test_helper"

class Boto::CLI::RubocopConfigTest < Minitest::Test
  GEM_ROOT = File.expand_path("../../..", __dir__)
  CONFIG_PATH = File.join(GEM_ROOT, "config", "rubocop.yml")

  def test_config_is_in_the_gem_files
    spec = Gem::Specification.load(File.join(GEM_ROOT, "boto-rb-cli.gemspec"))

    assert_includes spec.files, "config/rubocop.yml"
  end

  def test_rubocop_loads_the_shared_config
    rubocop = load_rubocop_or_skip
    config = rubocop::ConfigLoader.load_file(CONFIG_PATH)

    assert_equal "enable", config.for_all_cops["NewCops"]
    assert_equal false, config.for_cop("Style/Documentation")["Enabled"]
  end

  private

  def load_rubocop_or_skip
    require "rubocop"
    RuboCop
  rescue LoadError
    skip "rubocop gem not in the bundle"
  end
end
