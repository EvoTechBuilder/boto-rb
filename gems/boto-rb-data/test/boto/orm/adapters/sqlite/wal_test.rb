# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

# Processes that open a new file at once all switch it to WAL; the losers of that race wait instead of failing.
class SqliteWalTest < Minitest::Test
  PROCESSES = 4
  ROUNDS = 5

  def test_processes_opening_a_new_file_at_once_all_connect
    skip "needs fork" unless Process.respond_to?(:fork)

    ROUNDS.times do
      Dir.mktmpdir do |dir|
        url = "sqlite:#{File.join(dir, 'new.sqlite3')}"
        pids = Array.new(PROCESSES) { fork { exit!(open_and_write(url)) } }

        assert pids.map { Process.wait2(it).last }.all?(&:success?), "a process failed to open the file"
      ensure
        pids&.each do
          Process.kill(:KILL, it)
        rescue StandardError
          nil
        end
      end
    end
  end

  private

  def open_and_write(url)
    pool = Boto::Orm.connect(url, size: 1)
    pool.execute("CREATE TABLE IF NOT EXISTS t (id integer PRIMARY KEY)")
    pool.select("PRAGMA journal_mode").first.first == "wal"
  rescue StandardError
    false
  ensure
    pool&.disconnect
  end
end
