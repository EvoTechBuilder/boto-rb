# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/runner_harness"

# The runner's side of the panel: the slots of each queue, and a loop that keeps a picture of the queue while it runs.
module RunnerMonitoringTests
  PICTURE = { at: "2026-12-24T05:00:00.000Z" }.freeze

  def test_the_slots_show_the_size_and_the_jobs_in_flight_of_each_queue
    runner = build_runner(queues: { default: 5, urgent: 2 })

    assert_equal [{ queue: "default", slots: 5, busy: 0 }, { queue: "urgent", slots: 2, busy: 0 }], runner.slots
  end

  def test_a_running_loop_keeps_a_picture_for_the_next_telemetry_batch
    monitor = Boto::Jobs::Monitor.new(snapshot: PictureSource.new)
    monitor.watch(interval: RunnerHarness::POLL, mask: NoMask.new)
    runner = build_runner(monitor:)

    scenario do
      running(runner) do
        wait_for { monitor.drain&.fetch(:snapshot) }
      end
    end
  end

  class NoMask
    def filtered?(_name) = false
  end

  # Answers a picture on each read, as the database would through the Snapshot.
  class PictureSource
    def call(**) = RunnerMonitoringTests::PICTURE
  end
end

class RunnerMonitoringSqliteTest < Minitest::Test
  include RunnerHarness
  include SqliteFile
  include RunnerMonitoringTests
end

class RunnerMonitoringPostgresTest < Minitest::Test
  include RunnerHarness
  include RunnerMonitoringTests

  def database_url = postgres_url_or_skip
end
