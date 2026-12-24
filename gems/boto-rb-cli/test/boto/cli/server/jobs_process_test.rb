# frozen_string_literal: true

require "test_helper"
require "timeout"
require "support/fake_jobs"
require "stringio"

class Boto::CLI::Server::JobsProcessTest < Minitest::Test
  TIMEOUT = 7
  TERM_AFTER = 0.05

  # Stands in for ShutdownSignal: the TERM arrives after TERM_AFTER, and `repeated` says whether it came twice.
  class FakeSignals
    def initialize(repeated: false) = @repeated = repeated

    def install = yield

    def wait = sleep(TERM_AFTER)

    def repeated? = @repeated
  end

  class FakeServer
    def initialize(events) = @events = events

    def close_inherited_listeners = @events << [:listeners_closed]
  end

  # Jobs whose run fails at once.
  class FailingJobs
    def run = raise("boom")

    def stop(**) = nil
  end

  def test_closes_the_inherited_listeners_then_starts_runs_and_stops_the_apps
    events = []
    process = build(events, plugins: [plugin(events)])

    assert_equal 0, process.call

    assert_equal :listeners_closed, events.first.first
    assert_operator events.index([:start, "jobs"]), :<, events.index([:run, "jobs"])
    assert_equal [:stop_begin, "jobs", TIMEOUT], events.find { it.first == :stop_begin }
    assert_equal [:stop, "jobs"], events.last
  end

  def test_a_second_term_shortens_the_wait_to_none
    events = []
    jobs_plugin = plugin(events)

    build(events, plugins: [jobs_plugin], repeated: true).call

    assert_includes jobs_plugin.runners.first.timeouts, 0
  end

  def test_the_apps_stop_even_when_the_jobs_fail
    events = []
    process = Boto::CLI::Server::JobsProcess.new(server: FakeServer.new(events), jobs: FailingJobs.new,
                                                 apps: [FakeJobs::App.new("jobs", events)], shutdown_timeout: TIMEOUT,
                                                 out: StringIO.new, signals: -> { FakeSignals.new })

    assert_raises(RuntimeError) { process.call }
    assert_equal [:stop, "jobs"], events.last
  end

  # With the real signals: nobody sends one, so a process that waits for it would hang instead of being replaced.
  def test_jobs_that_fail_end_the_process_without_a_signal
    process = Boto::CLI::Server::JobsProcess.new(server: FakeServer.new([]), jobs: FailingJobs.new, apps: [],
                                                 shutdown_timeout: TIMEOUT, out: StringIO.new)

    assert_raises(RuntimeError) { Timeout.timeout(2) { process.call } }
  end

  private

  def plugin(events) = FakeJobs::Plugin.new("jobs", events)

  def build(events, plugins:, repeated: false)
    apps = [FakeJobs::App.new("jobs", events, plugins:)]
    jobs = Boto::CLI::Server::BackgroundJobs.new(apps:, out: StringIO.new)
    Boto::CLI::Server::JobsProcess.new(server: FakeServer.new(events), jobs:, apps:, shutdown_timeout: TIMEOUT,
                                       out: StringIO.new, signals: -> { FakeSignals.new(repeated:) })
  end
end
