# frozen_string_literal: true

require "test_helper"
require "json"
require "tmpdir"
require_relative "../../../support/queue_fixtures"
require_relative "../../../support/batch_fixtures"

module Boto
  module Jobs
    module Batch
      # Two processes start the same instance from two jobs: one runs it, the other is told it is running. One row.
      module InstancesRaceTests
        WORKER_CLOCK = 2_000

        def test_two_processes_start_the_same_instance_once
          skip "needs fork" unless Process.respond_to?(:fork)

          with_database_url do |url|
            records = seed(url)
            decisions = start_in_processes(url, records)

            assert_equal %w[already_running run], decisions.sort
            assert_equal 1, count_instances(url)
          end
        end

        private

        def seed(url)
          pool = JobDatabases.open(url)
          queue = Boto::Jobs::Queue.new(pool, clock: FixedClock.new(QueueFixtures::START))
          2.times { queue.enqueue(job: "Report", params: "{}", queue: "default") }
          records = Array.new(2) { queue.claim(queue: "default", limit: 1, jobs: %w[Report]).first }
          pool.disconnect
          records
        end

        # Each child writes its decision to its own pipe and exits with exit!, so no at_exit hook runs in it.
        def start_in_processes(url, records)
          pids = []
          readers = records.map do |record|
            reader, writer = IO.pipe
            pids << fork do
              reader.close
              exit!(report_start(url, record, writer) ? 0 : 1)
            end
            writer.close
            reader
          end
          decisions = readers.map(&:read)
          statuses = pids.map { Process.wait2(it).last }
          assert statuses.all?(&:success?), "a process failed"
          decisions
        ensure
          reap(pids)
        end

        def report_start(url, record, writer)
          pool = Boto::Orm.connect(url)
          identifying = { "day" => "2026-12-24" }
          decision = Instances.new(pool, clock: FixedClock.new(WORKER_CLOCK))
                              .start(record, identifying:, params: JSON.generate(identifying)).decision
          writer.write(decision.to_s)
          true
        rescue StandardError => e
          warn e.full_message
          false
        ensure
          pool&.disconnect
          writer.close
        end

        def count_instances(url)
          pool = Boto::Orm.connect(url)
          pool.select_column("SELECT COUNT(*) FROM boto_job_instances").first
        ensure
          pool&.disconnect
        end

        def reap(pids)
          pids.each do |pid|
            Process.wait(pid)
          rescue Errno::ECHILD
            nil
          end
        end
      end

      class InstancesRaceSqliteTest < Minitest::Test
        include InstancesRaceTests

        def with_database_url(&)
          Dir.mktmpdir do |dir|
            yield Boto::Database::SqliteUrl.from_path(File.join(dir, "jobs.sqlite3"))
          end
        end
      end

      class InstancesRacePostgresTest < Minitest::Test
        include InstancesRaceTests

        def with_database_url
          yield postgres_url_or_skip
        end
      end
    end
  end
end
