# frozen_string_literal: true

module Boto
  module Jobs
    # Claims jobs up to the free slots of each queue and runs each one in a task of its own. The loop wakes when a job
    # ends, so a full queue turns over without waiting for the next poll. Every wait goes through the loop's clock.
    class Runner
      POLL = 1
      HEARTBEAT = 30
      INTERRUPT_WAIT = 1
      JOIN_LIMIT = 5
      PREPARE_ATTEMPTS = 3
      PREPARE_WAIT = 1
      WAKE = :wake

      def initialize(pool:, queue:, registry:, queues:, scheduler: nil, output: $stderr, poll: POLL,
                     clock: Executor::MONOTONIC_CLOCK, heartbeat_every: HEARTBEAT,
                     recovery: Queue::Recovery.new(pool), sweeps: Sweeps.new(clock:), monitor: Monitor.new,
                     executor: Executor.new(queue:, registry:, output:, batches: default_batches(pool),
                                            monitor:))
        @pool = pool
        @queue = queue
        @registry = registry
        @queues = queues
        @scheduler = scheduler
        @output = output
        @poll = poll
        @clock = clock
        @heartbeat_every = heartbeat_every
        @recovery = recovery
        @sweeps = sweeps
        @monitor = monitor
        @executor = executor
        @failures = Failures.new(output)
        @in_flight = InFlight.new
        @wakeups = Thread::Queue.new
        @stopping = false
      end

      # Creates the tables once, in the parent process. A second replica racing on an empty database may fail once: the
      # retry finds the file applied and passes.
      def prepare(pause: Kernel.method(:sleep))
        attempts = 0
        begin
          Schema.apply(@pool)
        rescue StandardError
          attempts += 1
          raise if attempts == PREPARE_ATTEMPTS

          pause.call(PREPARE_WAIT)
          retry
        end
        nil
      end

      def run
        return if stopping?

        @job_names = @registry.jobs.map(&:name)
        @heartbeat = start_heartbeat
        @monitor.activate(slots: method(:slots), takes_actions: true)
        @pictures = Async::Task.current.async { @monitor.keep_fresh }
        until stopping?
          cycle
          wait_for_wakeup unless stopping?
        end
        nil
      ensure
        @pictures&.stop
      end

      # A second call only shortens the wait of the first: an impatient second signal passes timeout: 0.
      def stop(timeout:)
        @monitor.stop_taking_actions
        deadline = @clock.call + timeout
        @deadline = [@deadline, deadline].compact.min
        @wakeups.push(WAKE)
        return if stopping?

        @stopping = true
        wait_until(-> { @deadline }) { !@cycling && @in_flight.empty? }
        interrupt_remaining
        @heartbeat&.stop(join: JOIN_LIMIT)
        nil
      end

      def stopping? = @stopping

      def idle? = @in_flight.empty?

      def running = @in_flight.records

      # The slots of each queue now: its size and the jobs in flight. Read by the telemetry thread.
      def slots = @queues.map { |name, size| { queue: name.to_s, slots: size, busy: @in_flight.count(name.to_s) } }

      private

      # A batch that sees the stop ends its chunk and goes back to the queue inside the stop's deadline.
      def default_batches(pool)
        Batch::BatchRunner.new(pool:, clock: DatabaseClock.new(pool), stop: method(:stopping?))
      end

      def start_heartbeat
        Heartbeat.new(queue: @queue, records: -> { @in_flight.records }, wakeups: @wakeups,
                      interval: @heartbeat_every, output: @output).start
      end

      # The stop waits for the cycle too: it may be inside a claim, with jobs the database has already handed over.
      def cycle
        @cycling = true
        tick_scheduler
        @sweeps.due.each { |name| @failures.guard(name) { @recovery.public_send(name) } }
        @queues.each { |name, size| @failures.guard("claim #{name}") { claim(name.to_s, size) } }
      ensure
        @cycling = false
        @wakeups.push(WAKE) if stopping?
      end

      # The start is retried on the next cycle while the database is down; a failing tick does not stop the claims.
      def tick_scheduler
        return unless @scheduler

        @failures.guard("scheduler") do
          @scheduler.start unless @scheduler_started
          @scheduler_started = true
          @scheduler.tick
        end
      end

      # The queue column is a String: the declared Symbol name is converted here, at the edge of the database.
      def claim(name, size)
        free = size - @in_flight.count(name)
        return if free <= 0 || stopping?

        @queue.claim(queue: name, limit: free, jobs: @job_names).each { stopping? ? release(it) : start(it) }
      end

      def start(record)
        Async::Task.current.async { perform(record) }
      end

      # The fiber storage comes copied from the loop's: it is cleared, so nothing of the loop reaches the job.
      def perform(record)
        Fiber.current.storage&.each_key { Fiber[it] = nil }
        task = Async::Task.current
        @in_flight.add(record, task)
        @executor.call(record)
      rescue StandardError => e
        @output.puts("[boto] jobs: #{record.job} #{record.id} error: #{e.class}")
      ensure
        @in_flight.remove(task)
        @wakeups.push(WAKE)
      end

      def wait_for_wakeup
        handle(@wakeups.pop(timeout: @poll))
        handle(@wakeups.pop(timeout: 0)) until @wakeups.empty?
      end

      def handle(message)
        case message
        in [Heartbeat::LOST, records] then interrupt_lost(records)
        else nil
        end
      end

      # Stopped, not released: the job is no longer ours, so the record belongs to whoever took it.
      def interrupt_lost(records)
        @in_flight.entries_for(records).each { cancel(it.task) }
      end

      def interrupt_remaining
        entries = @in_flight.entries
        entries.each { cancel(it.task) }
        limit = @clock.call + INTERRUPT_WAIT
        wait_until(-> { limit }) { entries.all? { it.task.finished? } }
        entries.select { it.task.finished? }.each { give_back(it.record) }
      end

      def give_back(record)
        return unless release(record)

        @output.puts("[boto] job #{record.job} #{record.id} interrupted by the stop: back to the queue")
      end

      def cancel(task)
        task.cancel unless task.finished?
      end

      # Waits on the same wakeups as the loop, so a job that ends wakes the waiter at once.
      def wait_until(deadline)
        loop do
          return true if yield

          remaining = deadline.call - @clock.call
          return false if remaining <= 0

          handle(@wakeups.pop(timeout: [remaining, @poll].min))
        end
      end

      def release(record)
        @queue.release(record)
      rescue StandardError => e
        @output.puts("[boto] jobs: release of #{record.id} failed: #{e.class}")
        false
      end
    end
  end
end
