# frozen_string_literal: true

require "test_helper"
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

  private

  def build(events, pool: ->(**) {})
    Boto::CLI::Server::ServiceLoop.new(server: FakeServer.new(events), shutdown_timeout: 10, drain_delay: 2,
                                       out: StringIO.new, err: StringIO.new, worker_pool_factory: pool)
  end
end
