# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::BlockingGemsTest < Minitest::Test
  MYSQL_LOCK = <<~LOCK
    GEM
      remote: https://rubygems.org/
      specs:
        mysql2 (0.5.6)

    PLATFORMS
      ruby

    DEPENDENCIES
      mysql2

    BUNDLED WITH
       2.6.0
  LOCK
  RACK_LOCK = <<~LOCK
    GEM
      remote: https://rubygems.org/
      specs:
        rack (3.1.0)

    PLATFORMS
      ruby

    DEPENDENCIES
      rack

    BUNDLED WITH
       2.6.0
  LOCK

  def test_lock_with_mysql2_warns_to_use_trilogy
    Dir.mktmpdir do |root|
      File.write(File.join(root, "Gemfile.lock"), MYSQL_LOCK)

      warnings = Boto::CLI::Gemfiles::BlockingGems.new(root: root).warnings

      assert_equal 1, warnings.size
      assert_includes warnings.first, "trilogy"
      assert_includes warnings.first, "mysql2"
    end
  end

  def test_lock_without_blocking_gem_has_no_warning
    Dir.mktmpdir do |root|
      File.write(File.join(root, "Gemfile.lock"), RACK_LOCK)

      assert_empty Boto::CLI::Gemfiles::BlockingGems.new(root: root).warnings
    end
  end

  def test_missing_lock_has_no_warning
    Dir.mktmpdir do |root|
      assert_empty Boto::CLI::Gemfiles::BlockingGems.new(root: root).warnings
    end
  end
end
