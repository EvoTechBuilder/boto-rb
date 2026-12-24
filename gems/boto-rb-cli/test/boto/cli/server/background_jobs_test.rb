# frozen_string_literal: true

require "test_helper"
require "support/fake_jobs"
require "async"
require "stringio"

class Boto::CLI::Server::BackgroundJobsTest < Minitest::Test
  SHORT_WAIT = 0.02

  def test_an_app_without_a_jobs_plugin_has_nothing_to_run
    events = []
    jobs = build([FakeJobs::App.new("web", events)])

    jobs.prepare
    cycle(jobs, timeout: 1)

    assert_equal 0, jobs.processes
    assert_empty events
  end

  def test_plugin_of_needs_both_runner_and_processes
    half = Struct.new(:runner).new(nil)

    assert_nil Boto::CLI::Server::BackgroundJobs.plugin_of(FakeJobs::App.new("jobs", [], plugins: [half]))
    assert_nil Boto::CLI::Server::BackgroundJobs.plugin_of(Object.new)
  end

  def test_processes_is_the_largest_one_asked_for
    events = []
    jobs = build([app("a", events, processes: 1), app("b", events, processes: 3)])

    assert_equal 3, jobs.processes
  end

  def test_prepare_creates_the_tables_of_every_plugin
    events = []
    jobs = build([app("a", events), app("b", events)])

    jobs.prepare

    assert_equal [[:prepare, "a"], [:prepare, "b"]], events
  end

  def test_run_gives_each_app_a_runner
    events = []
    jobs = build([app("a", events), app("b", events)])

    cycle(jobs, timeout: 1)

    assert_includes events, [:run, "a"]
    assert_includes events, [:run, "b"]
  end

  def test_stop_begins_every_runner_before_any_of_them_ends
    events = []
    jobs = build([app("a", events), app("b", events)])

    cycle(jobs, timeout: 1)

    assert_equal %i[stop_begin stop_begin stop_end stop_end], events.map(&:first).grep(/\Astop/)
  end

  def test_an_interruption_shortens_the_wait_to_none
    events = []
    plugin = FakeJobs::Plugin.new("a", events)
    jobs = build([FakeJobs::App.new("a", events, plugins: [plugin])])
    interrupted = false

    Async do |task|
      running = task.async { jobs.run }
      stopping = task.async { jobs.stop(timeout: 5, interrupted: -> { interrupted }) }
      sleep SHORT_WAIT
      interrupted = true
      [running, stopping].each(&:wait)
    end

    assert_includes plugin.runners.first.timeouts, 0
  end

  def test_run_after_stop_builds_new_runners
    events = []
    plugin = FakeJobs::Plugin.new("a", events)
    jobs = build([FakeJobs::App.new("a", events, plugins: [plugin])])

    cycle(jobs, timeout: 1)
    cycle(jobs, timeout: 1)

    assert_equal 2, plugin.runners.size
    assert_equal 2, events.count([:run, "a"])
  end

  private

  def app(name, events, processes: 0)
    FakeJobs::App.new(name, events, plugins: [FakeJobs::Plugin.new(name, events, processes:)])
  end

  def build(apps) = Boto::CLI::Server::BackgroundJobs.new(apps:, out: StringIO.new)

  # Runs the jobs and stops them at once, as a drain does, then waits for both tasks.
  def cycle(jobs, timeout:)
    Async do |task|
      running = task.async { jobs.run }
      stopping = task.async { jobs.stop(timeout:) }
      [running, stopping].each(&:wait)
    end
  end
end
