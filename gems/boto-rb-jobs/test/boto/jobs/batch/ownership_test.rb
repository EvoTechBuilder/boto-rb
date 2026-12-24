# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/queue_fixtures"
require_relative "../../../support/batch_fixtures"

module Boto
  module Jobs
    module Batch
      # Shared by the SQLite and PostgreSQL classes: the check passes for the owner and refuses everyone else.
      module OwnershipTests
        def test_check_passes_for_the_owner
          Ownership.check!(@pool, batch_record)
        end

        def test_check_refuses_another_owner
          record = batch_record

          assert_raises(OwnershipLost) { Ownership.check!(@pool, record.with(owner: "someone-else")) }
        end

        def test_check_refuses_a_job_that_ended
          record = batch_record
          @queue.complete(record)

          assert_raises(OwnershipLost) { Ownership.check!(@pool, record) }
        end

        def test_guard_runs_the_block_inside_a_transaction_when_owned
          record = batch_record

          assert_equal :written, Ownership.guard(@pool, record) { :written }
        end
      end

      # PostgreSQL only: the check holds its row lock until the transaction that runs it commits.
      module OwnershipLockTests
        LOCK_TIMEOUT_SQL = "SET LOCAL lock_timeout = '100ms'"
        LATER = QueueFixtures::START + 1_000

        def test_recovery_waits_for_the_owner_check_to_commit
          record = batch_record
          other = Boto::Orm.connect(database_url)
          recovery = Queue::Recovery.new(other, clock: FixedClock.new(LATER))

          # The Orm hides the driver's message, so the proof is the pair: blocked while the check holds the row, then
          # passing once that transaction commits.
          @pool.transaction do
            Ownership.check!(@pool, record)
            assert_raises(Boto::Orm::Error) do
              other.transaction do
                other.execute(LOCK_TIMEOUT_SQL)
                recovery.recover
              end
            end
          end

          assert_equal 1, recovery.recover
        ensure
          other&.disconnect
        end
      end

      class OwnershipSqliteTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include BatchFixtures
        include OwnershipTests

        def database_url = JobsTestHelper::SQLITE_MEMORY_URL
      end

      class OwnershipPostgresTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include QueueFixtures
        include BatchFixtures
        include OwnershipTests
        include OwnershipLockTests

        def database_url = postgres_url_or_skip
      end
    end
  end
end
