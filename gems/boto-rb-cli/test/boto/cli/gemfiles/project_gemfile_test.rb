# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

class Boto::CLI::ProjectGemfileTest < Minitest::Test
  EVO_REMOTE = "https://gems.evo.com.br"
  GEMFILE = "apps/a/Gemfile"

  def setup
    @root = Dir.mktmpdir
    FileUtils.mkdir_p(File.join(@root, "apps", "a"))
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_simple_gem_has_no_requirements_and_default_source
    declaration = read(%(gem "pg"\n)).first

    assert_equal "pg", declaration.name
    assert_equal [], declaration.requirements
    assert_equal({ type: :rubygems, remote: "https://rubygems.org" }, declaration.source)
    assert_nil declaration.require
    assert_equal [], declaration.platforms
    assert_equal GEMFILE, declaration.file
    assert_equal 1, declaration.line
  end

  def test_gem_with_two_requirements
    declaration = read(%(gem "rails", "~> 12.0", ">= 12.1"\n)).first

    assert_equal ["~> 12.0", ">= 12.1"], declaration.requirements
  end

  def test_require_false_and_require_string
    declarations = read(%(gem "a", require: false\ngem "b", require: "x"\ngem "c", require: ["x", "y"]\n))

    assert_equal [false, ["x"], ["x", "y"]], declarations.map(&:require)
  end

  def test_block_source_is_normalized_without_trailing_slash
    gemfile = <<~RUBY
      source "#{EVO_REMOTE}" do
        gem "evo_auth"
      end
    RUBY

    assert_equal({ type: :rubygems, remote: EVO_REMOTE }, read(gemfile).first.source)
  end

  def test_global_source_applies_to_gems_without_own_source
    gemfile = %(source "#{EVO_REMOTE}"\ngem "evo_auth"\n)

    assert_equal({ type: :rubygems, remote: EVO_REMOTE }, read(gemfile).first.source)
  end

  def test_global_rubygems_source_is_rubygems
    gemfile = %(source "https://rubygems.org"\ngem "pg"\n)

    assert_equal({ type: :rubygems, remote: "https://rubygems.org" }, read(gemfile).first.source)
  end

  def test_git_source_keeps_only_present_refs
    declaration = read(%(gem "x", git: "https://example.com/x.git", tag: "v1"\n)).first

    assert_equal({ type: :git, uri: "https://example.com/x.git", tag: "v1" }, declaration.source)
  end

  def test_path_source_is_relative_to_the_root
    FileUtils.mkdir_p(File.join(@root, "vendor", "x"))

    declaration = read(%(gem "x", path: "../../vendor/x"\n)).first

    assert_equal({ type: :path, path: "vendor/x" }, declaration.source)
  end

  def test_platforms_are_symbols
    declaration = read(%(gem "x", platforms: :ruby\n)).first

    assert_equal [:ruby], declaration.platforms
  end

  def test_declarations_keep_file_order_and_lines
    declarations = read(%(gem "a"\n\ngem "b"\n))

    assert_equal [["a", 1], ["b", 3]], declarations.map { [_1.name, _1.line] }
  end

  def test_missing_gemfile_returns_no_declarations
    assert_empty project_gemfile.declarations
  end

  def test_declares_tells_whether_a_gem_is_in_the_project_gemfile
    read(%(gem "boto-rb-data", require: "boto/database"\n))

    assert project_gemfile.declares?("boto-rb-data")
    refute project_gemfile.declares?("boto-rb-security")
  end

  def test_invalid_gemfile_raises_with_its_relative_path
    gemfile = <<~RUBY
      gem "pg"
      def broken(
    RUBY

    error = assert_raises(Boto::CLI::Error) { read(gemfile) }

    assert_includes error.message, GEMFILE
  end

  private

  def read(gemfile)
    File.write(File.join(@root, GEMFILE), gemfile)
    project_gemfile.declarations
  end

  def project_gemfile = Boto::CLI::Gemfiles::ProjectGemfile.new(GEMFILE, root: @root)
end
