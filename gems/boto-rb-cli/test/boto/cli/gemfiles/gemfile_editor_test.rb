# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class Boto::CLI::GemfileEditorTest < Minitest::Test
  def test_missing_returns_only_the_gems_not_declared
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "Gemfile"), %(gem "pg", "~> 1.5"\n))

      missing = editor(dir).missing("pg" => %(gem "pg"), "sqlite3" => %(gem "sqlite3"))

      assert_equal({ "sqlite3" => %(gem "sqlite3") }, missing)
    end
  end

  def test_declaration_is_recognized_with_single_quotes
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "Gemfile"), "gem 'pg'\n")

      assert_empty editor(dir).missing("pg" => %(gem "pg"))
    end
  end

  def test_append_writes_after_content_without_final_newline
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "Gemfile"), %(source "https://rubygems.org"))

      editor(dir).append("sqlite3" => %(gem "sqlite3"))

      assert_equal %(source "https://rubygems.org"\ngem "sqlite3"\n), File.read(File.join(dir, "Gemfile"))
    end
  end

  def test_append_with_nothing_to_add_leaves_the_file_alone
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "Gemfile"), %(source "x"\n))

      editor(dir).append({})

      assert_equal %(source "x"\n), File.read(File.join(dir, "Gemfile"))
    end
  end

  def test_missing_gemfile_raises
    Dir.mktmpdir do |dir|
      error = assert_raises(Boto::CLI::Error) { editor(dir).missing({}) }

      assert_equal "Gemfile not found in #{dir}", error.message
    end
  end

  private

  def editor(dir) = Boto::CLI::Gemfiles::GemfileEditor.new(dir)
end
