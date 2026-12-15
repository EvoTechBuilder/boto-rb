# frozen_string_literal: true

require "test_helper"
require "stringio"
require "timeout"

module Boto
  module ManagementUi
    module Monitor
      class RetentionTest < Minitest::Test
        FakeClock = Struct.new(:now)

        NOW = Time.utc(2026, 12, 10, 12)
        DAY = 86_400

        # Records each purge; the queue lets a test wait for the thread without sleeping.
        class PurgeLog
          def initialize
            @calls = Thread::Queue.new
          end

          def purge(**cutoffs)
            @calls.push(cutoffs)
          end

          def next_call
            @calls.pop(timeout: 2)
          end
        end

        class FailingPurge < PurgeLog
          def purge(**cutoffs)
            super
            raise "disk full"
          end
        end

        def test_run_once_purges_with_the_windows_from_the_clock
          log = PurgeLog.new
          Retention.new(store: log, clock: FakeClock.new(NOW)).run_once

          assert_equal({ before_metrics: NOW - (7 * DAY), before_traces: NOW - (3 * DAY) }, log.next_call)
        end

        def test_windows_can_be_changed
          log = PurgeLog.new
          Retention.new(store: log, clock: FakeClock.new(NOW), metrics_days: 2, traces_days: 1).run_once

          assert_equal({ before_metrics: NOW - (2 * DAY), before_traces: NOW - DAY }, log.next_call)
        end

        def test_store_without_purge_is_left_alone
          assert_nil Retention.new(store: MemoryStore.new, clock: FakeClock.new(NOW)).run_once
        end

        def test_thread_purges_on_each_interval_and_stop_joins_it
          log = PurgeLog.new
          retention = Retention.new(store: log, clock: FakeClock.new(NOW), interval: 0.01)
          threads_before = Thread.list.size

          retention.start
          refute_nil log.next_call
          retention.stop

          assert_equal threads_before, Thread.list.size
        end

        def test_stop_wakes_a_thread_waiting_for_a_long_interval
          retention = Retention.new(store: PurgeLog.new, clock: FakeClock.new(NOW), interval: 3600)

          retention.start
          Timeout.timeout(2) { retention.stop }
        end

        def test_a_failed_purge_is_logged_and_the_thread_keeps_going
          log = StringIO.new
          store = FailingPurge.new
          retention = Retention.new(store: store, clock: FakeClock.new(NOW), interval: 0.01, log: log)

          retention.start
          refute_nil store.next_call
          refute_nil store.next_call
          retention.stop

          assert_includes log.string, "disk full"
        end
      end
    end
  end
end
