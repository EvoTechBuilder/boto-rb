# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/queue_fixtures"

module Boto
  module Jobs
    class Queue
      # Shared by the SQLite and PostgreSQL classes: the heartbeat of the running jobs and who still holds them.
      module OwnershipTests
        def test_heartbeat_returns_only_the_records_still_held
          enqueue
          enqueue
          kept, lost = claim(limit: 2)
          @queue.release(lost)

          assert_equal [kept.id], @queue.heartbeat([kept, lost]).map(&:id)
        end

        def test_heartbeat_moves_the_heartbeat_to_the_clock
          id = enqueue
          record = claim.first
          @clock.advance(30)
          @queue.heartbeat([record])

          assert_equal QueueFixtures::START + 30, row(id)["heartbeat_at"]
        end

        def test_heartbeat_of_nothing_is_empty
          assert_empty @queue.heartbeat([])
        end

        def test_owned_is_true_until_the_job_ends
          enqueue
          record = claim.first

          assert @queue.owned?(record)
          @queue.complete(record)
          refute @queue.owned?(record)
        end

        def test_owned_is_false_for_another_owner
          enqueue
          record = claim.first

          refute @queue.owned?(record.with(owner: "someone-else"))
        end
      end

      class OwnershipSqliteTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include OwnershipTests

        def database_url = JobsTestHelper::SQLITE_MEMORY_URL
      end

      class OwnershipPostgresTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include OwnershipTests

        def database_url = postgres_url_or_skip
      end
    end
  end
end
