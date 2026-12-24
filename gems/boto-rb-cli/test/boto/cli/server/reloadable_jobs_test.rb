# frozen_string_literal: true

require "test_helper"
require "support/fake_jobs"
require "async"
require "stringio"

class Boto::CLI::Server::ReloadableJobsTest < Minitest::Test
  INTERVAL = 0.01
  STOP_TIMEOUT = 0.1
  POLL = 0.01
  LIMIT = 2
  NAME = "api"
  PORT = 3000
  OTHER_PORT = 3001
  RUN = [:run, NAME].freeze
  PREPARE = [:prepare, NAME].freeze
  STOPPED = [:stop_end, NAME].freeze

  # The reloader side the jobs use: apps by port, check under a real mutex (as the Reloader's), and draining.
  # A step is the apps of the next boot, or :fail for a reload that breaks. A reload calls the jobs' callbacks.
  class FakeReloader
    attr_accessor :apps_by_port, :on_reload
    attr_reader :checks, :events

    def initialize(apps_by_port, events)
      @apps_by_port = apps_by_port
      @events = events
      @steps = []
      @mutex = Thread::Mutex.new
      @draining = false
      @checks = 0
      @on_reload = -> {}
    end

    def connect(jobs) = @jobs = jobs

    def queue(step) = @steps << step

    def check
      @checks += 1
      @mutex.synchronize { refresh } unless @draining
    end

    def draining? = @draining

    def start_draining = @draining = true

    private

    def refresh
      step = @steps.shift
      reload(step) if step
    end

    def reload(step)
      @jobs.before_reload
      @events << :shutdown
      @on_reload.call
      return if step == :fail

      @apps_by_port = step
      @jobs.after_reload
    end
  end

  # A runner with one job that calls the reloader, as a request to its own app would. Stop cancels the job once the
  # timeout passes, as the real runner gives the job back.
  class RequestingRunner
    def initialize(reloader, events)
      @reloader = reloader
      @events = events
      @stopped = false
      @job = nil
    end

    def run
      @events << RUN
      @job = Async::Task.current.async { calls_reloader }
      sleep POLL until @stopped
    end

    def stop(timeout:, **)
      @stopped = true
      deadline = now + timeout
      sleep POLL until @job.nil? || @job.finished? || now >= deadline
      return if @job.nil? || @job.finished?

      @job.stop
      @events << [:job_cancelled]
    end

    private

    def calls_reloader
      loop do
        @reloader.check
        sleep POLL
      end
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  class RequestingPlugin
    def initialize(reloader, events)
      @reloader = reloader
      @events = events
    end

    def processes = 0

    def runner(**) = RequestingRunner.new(@reloader, @events)
  end

  def test_the_runners_stop_before_the_boot_shuts_down_and_the_new_ones_start_after
    events = []
    reloader, jobs = build({ PORT => app(events) }, events)
    in_reactor(jobs) do
      start(jobs)
      assert wait_until { events.count(RUN) == 1 }
      reloader.queue({ PORT => app(events) })

      reloader.check

      assert wait_until { events.count(RUN) == 2 }
      assert_equal [RUN, [:stop_begin, NAME, STOP_TIMEOUT], STOPPED, :shutdown, RUN], events
    end
  end

  def test_a_change_is_seen_by_the_watch_without_a_request
    events = []
    reloader, jobs = build({ PORT => app(events) }, events)
    in_reactor(jobs) do
      start(jobs)
      assert wait_until { events.count(RUN) == 1 }
      reloader.queue({ PORT => app(events) })

      assert wait_until { events.count(RUN) == 2 }
      assert_operator reloader.checks, :>, 0
    end
  end

  def test_a_failed_reload_leaves_the_jobs_stopped_until_a_reload_works
    events = []
    reloader, jobs = build({ PORT => app(events) }, events)
    in_reactor(jobs) do
      start(jobs)
      assert wait_until { events.count(RUN) == 1 }
      reloader.queue(:fail)
      reloader.check

      sleep POLL * 5
      assert_equal 1, events.count(RUN)
      reloader.queue({ PORT => app(events) })
      assert wait_until { events.count(RUN) == 2 }
    end
  end

  # The middle boot may start and stop or never start, depending on the scheduling; the invariant is the same.
  def test_two_reloads_in_a_row_never_have_two_boots_running
    events = []
    reloader, jobs = build({ PORT => app(events) }, events)
    in_reactor(jobs) do
      start(jobs)
      assert wait_until { events.count(RUN) == 1 }
      reloader.queue({ PORT => app(events) })
      reloader.queue({ PORT => app(events) })

      reloader.check
      reloader.check

      assert wait_until { events.count(RUN) - events.count(STOPPED) == 1 }
      running = 0
      events.each do |event|
        running += 1 if event == RUN
        running -= 1 if event == STOPPED
        assert_operator running, :<=, 1
      end
      assert_equal 2, events.count(:shutdown)
    end
  end

  def test_a_plugin_that_appears_is_prepared_before_it_runs_and_one_that_disappears_runs_nothing
    events = []
    reloader, jobs = build({ PORT => FakeJobs::App.new(NAME, events) }, events)
    in_reactor(jobs) do
      start(jobs)
      reloader.queue({ PORT => app(events) })
      reloader.check
      assert wait_until { events.count(RUN) == 1 }
      assert_equal [PREPARE, RUN], events.select { [PREPARE, RUN].include?(it) }

      reloader.queue({ PORT => FakeJobs::App.new(NAME, events) })
      reloader.check
      sleep POLL * 5

      assert_equal 1, events.count(RUN)
      assert_equal 1, events.count(PREPARE)
    end
  end

  def test_without_jobs_the_watch_never_checks
    events = []
    reloader, jobs = build({ PORT => FakeJobs::App.new(NAME, events) }, events)
    in_reactor(jobs) do
      start(jobs)
      sleep POLL * 10

      assert_equal 0, reloader.checks
    end
  end

  def test_a_drain_during_a_reload_starts_no_runner
    events = []
    reloader, jobs = build({ PORT => app(events) }, events)
    in_reactor(jobs) do
      start(jobs)
      assert wait_until { events.count(RUN) == 1 }
      reloader.on_reload = -> { reloader.start_draining }
      reloader.queue({ PORT => app(events) })

      reloader.check
      sleep POLL * 5

      assert_equal 1, events.count(RUN)
      assert_includes events, :shutdown
    end
  end

  def test_a_stop_during_a_reload_waits_for_it_and_starts_nothing
    events = []
    reloader, jobs = build({ PORT => app(events) }, events)
    in_reactor(jobs) do
      start(jobs)
      assert wait_until { events.count(RUN) == 1 }
      reloader.queue({ PORT => app(events) })

      [Async::Task.current.async { reloader.check }, Async::Task.current.async { jobs.stop(timeout: STOP_TIMEOUT) }]
        .each(&:wait)
    end

    assert_equal 1, events.count(RUN)
    assert_includes events, :shutdown
  end

  # The fibers that wait for the mutex do not hold up the reactor: the ticker runs while the reload holds it.
  def test_other_fibers_keep_running_while_a_reload_holds_the_mutex
    events = []
    reloader, jobs = build({ PORT => app(events) }, events)
    in_reactor(jobs) do
      start(jobs)
      assert wait_until { events.count(RUN) == 1 }
      reloader.queue({ PORT => app(events) })
      ticks = 0
      ticker = Async::Task.current.async do
        3.times do
          sleep POLL
          ticks += 1
        end
      end
      waiters = Array.new(2) { Async::Task.current.async { reloader.check } }

      [ticker, *waiters].each(&:wait)

      assert_equal 3, ticks
    end
  end

  # The reload waits for the job to give up at the timeout; the job's own call into the reloader waits on the mutex.
  def test_a_job_that_calls_the_reloader_does_not_deadlock_the_reload
    events = []
    reloader = FakeReloader.new({}, events)
    reloader.apps_by_port = { PORT => app(events, plugin: RequestingPlugin.new(reloader, events)) }
    jobs = wire(reloader)
    in_reactor(jobs) do
      start(jobs)
      assert wait_until { events.count(RUN) == 1 }
      reloader.queue({ PORT => app(events, plugin: RequestingPlugin.new(reloader, events)) })

      reloader.check

      assert wait_until { events.count(RUN) == 2 }
      assert_includes events, [:job_cancelled]
    end
  end

  def test_each_app_with_jobs_stops_and_starts_again
    events = []
    reloader, jobs = build({ PORT => app(events), OTHER_PORT => app(events) }, events)
    in_reactor(jobs) do
      start(jobs)
      assert wait_until { events.count(RUN) == 2 }
      reloader.queue({ PORT => app(events), OTHER_PORT => app(events) })

      reloader.check

      assert wait_until { events.count(RUN) == 4 }
      assert_equal 2, events.take_while { it != :shutdown }.count { it.first == :stop_end }
    end
  end

  def test_stop_without_jobs_returns_at_once
    _reloader, jobs = build({ PORT => FakeJobs::App.new(NAME, []) }, [])

    Sync { jobs.stop(timeout: STOP_TIMEOUT) }
  end

  private

  def app(events, plugin: FakeJobs::Plugin.new(NAME, events))
    FakeJobs::App.new(NAME, events, plugins: [plugin])
  end

  def build(apps_by_port, events)
    reloader = FakeReloader.new(apps_by_port, events)
    [reloader, wire(reloader)]
  end

  def wire(reloader)
    jobs = Boto::CLI::Server::ReloadableJobs.new(out: StringIO.new, interval: INTERVAL, stop_timeout: STOP_TIMEOUT)
    reloader.connect(jobs)
    jobs.bind(reloader)
    jobs
  end

  def start(jobs) = Async::Task.current.async { jobs.run }

  # The limit makes a hang fail; the ensure stops the runners so the reactor can end.
  def in_reactor(jobs, &)
    Sync do |task|
      task.with_timeout(LIMIT, &)
    ensure
      jobs.stop(timeout: 0)
    end
  end

  def wait_until
    deadline = now + LIMIT
    sleep POLL until yield || now >= deadline
    yield
  end

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end
