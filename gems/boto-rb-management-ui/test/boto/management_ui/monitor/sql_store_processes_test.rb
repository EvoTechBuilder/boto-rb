# frozen_string_literal: true

require "test_helper"
require "boto/database"
require "tmpdir"
require_relative "batch_fixture"

module Boto
  module ManagementUi
    module Monitor
      # Gateway workers (--processes) share one SQLite file: they migrate and ingest at the same time.
      class SqlStoreProcessesTest < Minitest::Test
        WORKERS = 2
        BATCHES = 25

        def test_workers_migrate_and_ingest_the_same_file_without_losing_batches
          skip "needs fork" unless Process.respond_to?(:fork)

          Dir.mktmpdir do |dir|
            path = File.join(dir, "monitor.sqlite3")
            pids = Array.new(WORKERS) { fork { exit!(worker(path) ? 0 : 1) } }
            statuses = pids.map { |pid| Process.wait2(pid).last }

            assert statuses.all?(&:success?), "a worker failed"
            assert_equal WORKERS * BATCHES, total_requests(path)
          end
        end

        private

        def worker(path)
          database = open_file(path)
          Schema.apply(database)
          store = SqlStore.new(database: database)
          batch = BatchFixture.batch("routes" => [BatchFixture.route("count" => 1)], "errors" => [], "traces" => [])
          BATCHES.times { store.ingest(BatchSchema.validate(batch), received_at: Time.now) }
          true
        rescue StandardError => e
          warn e.full_message
          false
        end

        def total_requests(path)
          database = open_file(path)
          database.query(:boto_monitor_series).where(kind: "routes").all.sum { _1[:count] }
        ensure
          database&.disconnect
        end

        def open_file(path)
          Boto::Orm.connect(Boto::Database::SqliteUrl.from_path(path))
        end
      end
    end
  end
end
