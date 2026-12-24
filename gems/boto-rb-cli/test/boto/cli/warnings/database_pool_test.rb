# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class Boto::CLI::Warnings::DatabasePoolTest < Minitest::Test
  def test_reads_the_production_pool
    assert_equal 3, pool_of("production:\n  adapter: sqlite\n  database: db/app.sqlite3\n  pool: 3\n")
  end

  def test_defaults_to_five_when_the_block_sets_no_pool
    assert_equal 5, pool_of("production:\n  adapter: sqlite\n  database: db/app.sqlite3\n")
  end

  def test_nil_without_a_database_yml
    assert_nil pool_of(nil)
  end

  def test_nil_when_the_file_cannot_be_read
    assert_nil pool_of("development:\n  adapter: sqlite\n  database: db/app.sqlite3\n")
  end

  private

  def pool_of(text)
    Dir.mktmpdir do |dir|
      if text
        FileUtils.mkdir_p(File.join(dir, "config"))
        File.write(File.join(dir, "config", "database.yml"), text)
      end
      Boto::CLI::Warnings::DatabasePool.of(dir: dir, env: {})
    end
  end
end
