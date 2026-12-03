# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::RootGemfileTest < Minitest::Test
  ROOT_GEMFILE = <<~GEMFILE
    source "https://rubygems.org"
    gem "boto-rb"
    eval_gemfile "Gemfile.projects"
  GEMFILE

  def test_lists_the_gems_declared_in_the_root_gemfile
    Dir.mktmpdir do |root|
      File.write(File.join(root, "Gemfile"), ROOT_GEMFILE)

      assert_equal ["boto-rb"], Boto::CLI::Gemfiles::RootGemfile.new(root).gem_names
    end
  end

  def test_ignores_gemfile_projects_even_when_it_has_gems
    Dir.mktmpdir do |root|
      File.write(File.join(root, "Gemfile"), ROOT_GEMFILE)
      File.write(File.join(root, "Gemfile.projects"), %(gem "stripe"\n))

      assert_equal ["boto-rb"], Boto::CLI::Gemfiles::RootGemfile.new(root).gem_names
    end
  end

  def test_missing_gemfile_raises
    Dir.mktmpdir do |root|
      error = assert_raises(Boto::CLI::Error) { Boto::CLI::Gemfiles::RootGemfile.new(root).gem_names }
      assert_equal "Gemfile not found in #{root}", error.message
    end
  end

  def test_bundler_error_is_reported_as_gemfile_error
    Dir.mktmpdir do |root|
      File.write(File.join(root, "Gemfile"), %(gem "rack"\nend\n))

      error = assert_raises(Boto::CLI::Error) { Boto::CLI::Gemfiles::RootGemfile.new(root).gem_names }
      assert_match(/\AGemfile: /, error.message)
    end
  end
end
