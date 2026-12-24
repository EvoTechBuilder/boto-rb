# frozen_string_literal: true

# The jobs scenario (proposal 0082): the cost of perform_later, jobs per second of one jobs process, and the memory of
# the processes of a `boto deploy`. The first two run in this process on a SQLite file; the memory is read from the
# solution of the tests of boto-rb-jobs, which runs with real processes. Run it from the root, on its bundle:
#
#   RUBY_YJIT_ENABLE=1 bundle exec ruby benchmarks/jobs.rb [database_url]
require "async"
require "English"
require "json"
require "boto/jobs"
require_relative "../gems/boto-rb-jobs/test/support/job_databases"
require_relative "../gems/boto-rb-jobs/test/support/jobs_solution"

module BenchJobs
  ROUNDS = 3
  ENQUEUES = 2_000
  DRAINED = 5_000
  SLOTS = [1, 5, 10].freeze
  SETTLE_SECONDS = 3
  STOP_TIMEOUT = 5
  PARAMS = '{"order_id":1}'
  KIB = 1024.0

  # The empty job: it only counts, so the drain knows when the last one ran.
  class Noop < Boto::Job
    param :order_id, Integer

    class << self
      attr_accessor :performed
    end

    def perform(**) = self.class.performed += 1
  end

  module_function

  def run(url)
    Dir.mktmpdir("boto-bench-jobs") do |dir|
      pool = JobDatabases.open(url || "sqlite://#{File.join(dir, 'jobs.sqlite3')}")
      puts "database: #{pool.dialect.name}, ruby #{RUBY_VERSION}, yjit: #{RubyVM::YJIT.enabled?}"
      report_enqueue(pool)
      SLOTS.each { report_drain(pool, it) }
      JobDatabases.reset(pool)
      pool.disconnect
    end
    report_memory
  end

  def report_enqueue(pool)
    queue = Boto::Jobs::Queue.new(pool)
    enqueue = -> { queue.enqueue(job: Noop.name, params: PARAMS, queue: "default") }
    100.times { enqueue.call }
    seconds = median { elapsed { ENQUEUES.times { enqueue.call } } }
    before = GC.stat(:total_allocated_objects)
    ENQUEUES.times { enqueue.call }
    objects = (GC.stat(:total_allocated_objects) - before) / ENQUEUES.to_f
    puts format("enqueue: %<us>.0f us, %<objects>.0f objects", us: seconds / ENQUEUES * 1_000_000, objects:)
  end

  def report_drain(pool, slots)
    seconds = median do
      pool.execute("DELETE FROM boto_jobs")
      fill(pool)
      elapsed { drain(pool, slots) }
    end
    puts format("drain, %<slots>2d slots: %<rate>.0f jobs/s", slots:, rate: DRAINED / seconds)
  end

  def fill(pool)
    queue = Boto::Jobs::Queue.new(pool)
    pool.transaction { DRAINED.times { queue.enqueue(job: Noop.name, params: PARAMS, queue: "default") } }
  end

  # A real runner with an empty job: what is left is the cost of the queue itself.
  def drain(pool, slots)
    Noop.performed = 0
    queue = Boto::Jobs::Queue.new(pool)
    runner = Boto::Jobs::Runner.new(pool:, queue:, registry: Boto::Jobs::Registry.new(BenchJobs),
                                    queues: { default: slots })
    Sync do |task|
      running = task.async { runner.run }
      sleep 0.01 until Noop.performed == DRAINED
      runner.stop(timeout: STOP_TIMEOUT)
      running.wait
    end
  end

  def report_memory
    solution = JobsSolution.new
    solution.start
    solution.enqueue("note")
    sleep SETTLE_SECONDS
    pids = [solution.pid, *`pgrep -P #{solution.pid}`.split.map(&:to_i)]
    jobs_pid = solution.effects.first.last
    pids.each { puts format("memory: %<role>s %<size>s", role: role(it, solution.pid, jobs_pid), size: memory(it)) }
  ensure
    solution&.close
  end

  def role(pid, supervisor, jobs_pid)
    { supervisor => "supervisor", jobs_pid => "jobs process" }.fetch(pid, "web worker")
  end

  # On macOS the RSS leaves out the compressed pages: `footprint` counts them.
  def memory(pid)
    return `footprint -p #{pid}`[/Footprint: ([\d.]+ \w+)/, 1] if RUBY_PLATFORM.include?("darwin")

    format("%<mib>.0f MB", mib: File.read("/proc/#{pid}/smaps_rollup")[/^Pss:\s+(\d+)/, 1].to_i / KIB)
  end

  def median(&) = Array.new(ROUNDS, &).sort[ROUNDS / 2]

  def elapsed
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
    Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  end
end

BenchJobs.run(ARGV.first)
