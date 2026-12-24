# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../../../support/queue_fixtures"

module Boto
  module Jobs
    class Queue
      # Four processes claim from one database until it is empty: every job must be taken exactly once.
      module ClaimRaceTests
        WORKERS = 4
        JOBS = 200
        CLAIM_LIMIT = 10
        WORKER_CLOCK = 2_000

        def test_processes_take_each_job_exactly_once
          skip "needs fork" unless Process.respond_to?(:fork)

          with_database_url do |url|
            JobDatabases.open(url).then { |pool| seed(pool) }
            ids, statuses = claim_in_processes(url)

            assert statuses.all?(&:success?), "a worker failed"
            assert_equal JOBS, ids.size
            assert_equal JOBS, ids.uniq.size
          end
        end

        private

        def seed(pool)
          queue = Queue.new(pool, clock: FixedClock.new(QueueFixtures::START))
          JOBS.times { queue.enqueue(job: "Report", params: "{}", queue: "default") }
          pool.disconnect
        end

        # Each child writes its ids to its own pipe and exits with exit!, so no at_exit hook runs in it.
        def claim_in_processes(url)
          pids = []
          readers = Array.new(WORKERS) do
            reader, writer = IO.pipe
            pids << fork do
              reader.close
              exit!(report_claims(url, writer) ? 0 : 1)
            end
            writer.close
            reader
          end
          ids = readers.flat_map { it.read.split(",").map(&:to_i) }
          [ids, pids.map { Process.wait2(it).last }]
        ensure
          reap(pids)
        end

        def report_claims(url, writer)
          pool = Boto::Orm.connect(url)
          queue = Queue.new(pool, clock: FixedClock.new(WORKER_CLOCK))
          ids = []
          loop do
            records = queue.claim(queue: "default", limit: CLAIM_LIMIT, jobs: %w[Report])
            break if records.empty?

            ids.concat(records.map(&:id))
          end
          writer.write(ids.join(","))
          true
        rescue StandardError => e
          warn e.full_message
          false
        ensure
          pool&.disconnect
          writer.close
        end

        def reap(pids)
          pids.each do |pid|
            Process.wait(pid)
          rescue Errno::ECHILD
            nil
          end
        end
      end

      class ClaimRaceSqliteTest < Minitest::Test
        include ClaimRaceTests

        def with_database_url(&)
          Dir.mktmpdir do |dir|
            yield Boto::Database::SqliteUrl.from_path(File.join(dir, "jobs.sqlite3"))
          end
        end
      end

      class ClaimRacePostgresTest < Minitest::Test
        include ClaimRaceTests

        def with_database_url
          yield postgres_url_or_skip
        end
      end
    end
  end
end
