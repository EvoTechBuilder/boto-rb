# frozen_string_literal: true

require "test_helper"
require "support/fake_jobs"
require "stringio"

class Boto::CLI::ServiceLoopTest < Minitest::Test
  class FakeServer
    attr_reader :events

    def initialize(events) = @events = events
    def bind = events << :bind
    def run = events << :run
  end

  class FakeSignals
    def install = yield
    def repeated? = false
  end

  class FakeApp
    def initialize(events) = @events = events
    def start = @events << :start
    def stop = @events << :stop
  end

  def test_invalid_shutdown_options_raise
    assert_raises(Boto::CLI::Error) do
      Boto::CLI::Server::ServiceLoop.check_shutdown!(shutdown_timeout: 0, drain_delay: 0)
    end
    assert_raises(Boto::CLI::Error) do
      Boto::CLI::Server::ServiceLoop.check_shutdown!(shutdown_timeout: 5, drain_delay: -1)
    end
    assert_nil Boto::CLI::Server::ServiceLoop.check_shutdown!(shutdown_timeout: 5, drain_delay: 0)
  end

  def test_run_serves_until_the_signal_and_returns_success
    events = []

    assert_equal 0, build(events).run(FakeSignals.new)
    assert_equal [:run], events
  end

  def test_workers_bind_stop_the_parent_apps_and_run_the_block_before_forking
    events = []
    pools = []
    service = build(events, pool: ->(**options) { (pools << options) && Struct.new(:run).new(nil) })

    service.run_workers(count: 3, apps: [FakeApp.new(events)]) { events << :block }

    assert_equal %i[bind stop block], events
    assert_equal 3, pools.first[:count]
    assert_equal 10 + 2 + Boto::CLI::Server::ServiceLoop::EXIT_MARGIN, pools.first[:timeout]
  end

  def test_jobs_of_their_own_reach_the_pool_as_a_background_with_their_count
    pools = []
    jobs = Boto::CLI::Server::BackgroundJobs.new(apps: [jobs_app(processes: 2)], out: StringIO.new)
    service = build([], pool: ->(**) { RecordingPool.new(pools) })

    service.run_workers(count: 1, apps: [], jobs:)

    assert_kind_of Boto::CLI::Server::JobsProcess, pools.first[:background]
    assert_equal 2, pools.first[:background_count]
  end

  def test_without_jobs_the_pool_gets_no_background
    pools = []
    service = build([], pool: ->(**) { RecordingPool.new(pools) })

    service.run_workers(count: 1, apps: [])

    refute pools.first.key?(:background)
  end

  private

  # Records the options of each run, and runs no worker.
  class RecordingPool
    def initialize(pools) = @pools = pools

    def run(**options)
      @pools << options
    end
  end

  def jobs_app(processes:)
    FakeJobs::App.new("jobs", [], plugins: [FakeJobs::Plugin.new("jobs", [], processes:)])
  end

  def build(events, pool: ->(**) {})
    Boto::CLI::Server::ServiceLoop.new(server: FakeServer.new(events), shutdown_timeout: 10, drain_delay: 2,
                                       out: StringIO.new, err: StringIO.new, worker_pool_factory: pool)
  end
end
