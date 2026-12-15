# frozen_string_literal: true

require "test_helper"
require "async"
require "fileutils"
require "tmpdir"

# Two connections on one file: the second writer waits for the first one's lock instead of failing.
class SqliteBusyTimeoutTest < Minitest::Test
  HOLD_SECONDS = 0.1

  def setup
    @dir = Dir.mktmpdir
    @pool = Boto::Orm.connect("sqlite:#{File.join(@dir, 'busy.sqlite3')}", size: 2)
    @pool.execute("CREATE TABLE items (id integer PRIMARY KEY, name text)")
  end

  def teardown
    @pool.disconnect
    FileUtils.remove_entry(@dir)
  end

  def test_a_second_writer_waits_for_the_lock_and_the_reactor_keeps_running
    ticks = 0
    Sync do
      holder = Async do
        @pool.transaction do
          @pool.execute("INSERT INTO items (name) VALUES ('a')") && sleep(HOLD_SECONDS)
        end
      end
      ticker = Async { 5.times { sleep(HOLD_SECONDS / 10) && ticks += 1 } }
      Async { @pool.execute("INSERT INTO items (name) VALUES ('b')") }.wait
      [holder, ticker].each(&:wait)
    end

    assert_equal 2, @pool.select("SELECT COUNT(*) FROM items").first.first
    assert_equal 5, ticks
  end

  # Read then write in both: deferred transactions would deadlock and SQLite would fail one at once without waiting.
  def test_two_transactions_that_read_then_write_both_commit
    Sync do
      writers = %w[a b].map do |name|
        Async do
          @pool.transaction do
            @pool.select("SELECT COUNT(*) FROM items")
            sleep(HOLD_SECONDS / 2)
            @pool.execute("INSERT INTO items (name) VALUES (?)", [name])
          end
        end
      end
      writers.each(&:wait)
    end

    assert_equal 2, @pool.select("SELECT COUNT(*) FROM items").first.first
  end
end
