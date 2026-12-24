# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # Forks the workers that serve in production and supervises them. A worker that exits on its own is replaced;
      # on TERM or INT every worker is asked to drain, and the ones still running after the timeout are killed.
      # A worker that exits soon after it started (a boot that fails, a crash on every request) is replaced after a
      # growing delay, and after MAX_QUICK_EXITS in a row the pool stops with status 1 instead of forking in a loop.
      # Jobs processes (background) are replaced the same way, but they never stop the pool and never count
      # against the web workers. It has its own supervisor on purpose: async-container sends INT before TERM,
      # which would cut the drain short.
      class WorkerPool
        SIGNALS = %w[TERM INT].freeze
        TERM = "TERM"
        KILL = "KILL"
        POLL_INTERVAL = 0.1
        SIGNAL_CHUNK = 64
        BYTE = "x"
        SUCCESS = 0
        FAILURE = 1
        WEB = :web
        BACKGROUND = :background
        LABELS = { WEB => "worker", BACKGROUND => "jobs process" }.freeze
        MONOTONIC_CLOCK = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
        # A worker that lived less than this counts as a quick exit.
        QUICK_EXIT_SECONDS = 10
        FIRST_RESTART_DELAY = 0.5
        MAX_RESTART_DELAY = 30
        # Caps the doubling, so a long run of quick exits does not compute a huge power of two.
        MAX_BACKOFF_STEPS = 16
        MAX_QUICK_EXITS = 10
        RESTART_MESSAGE = "[boto] %<label>s %<pid>s exited (%<status>s), starting another in %<delay>ss"
        GIVE_UP_MESSAGE = "[boto] %<count>s workers exited within %<seconds>ss of starting; stopping. " \
                          "Check the error above: the boot or every request is failing"
        NO_BACKGROUND = "background_count needs a background callable"

        def initialize(count:, timeout:, err:, process: Process, clock: MONOTONIC_CLOCK,
                       first_restart_delay: FIRST_RESTART_DELAY, max_restart_delay: MAX_RESTART_DELAY,
                       max_quick_exits: MAX_QUICK_EXITS)
          @count = count
          @first_restart_delay = first_restart_delay
          @max_restart_delay = max_restart_delay
          @max_quick_exits = max_quick_exits
          @timeout = timeout
          @err = err
          @process = process
          @clock = clock
          @reader, @writer = IO.pipe
          @roster = Roster.new
          @signals = 0
          @stopping = false
          @failed = false
        end

        # Same as a signal from the terminal, for code that is not a signal handler. Call it from any thread.
        def stop
          @writer.write_nonblock(BYTE, exception: false)
        end

        # Runs the block in each web worker and `background` in each of the `background_count` jobs processes.
        # Returns the supervisor's status: 0 when every web worker drained, 1 otherwise.
        # Single use: the pipes are closed at the end.
        def run(background: nil, background_count: 0, &worker)
          raise ArgumentError, NO_BACKGROUND if background.nil? && background_count.positive?

          @owner = @process.pid
          @callables = { WEB => worker, BACKGROUND => background }
          with_signals do
            @count.times { start_worker(WEB) }
            background_count.times { start_worker(BACKGROUND) }
            supervise
          end
        ensure
          abandon_workers
          @reader.close
          @writer.close
        end

        private

        def supervise
          loop do
            IO.select([@reader], nil, nil, POLL_INTERVAL)
            receive_signals
            reap
            start_due_workers
            return exit_status if @stopping && @roster.empty?

            kill_workers if escalate?
          end
        end

        def exit_status = @failed ? FAILURE : SUCCESS

        def escalate?
          @stopping && (@signals > 1 || now >= @deadline)
        end

        def receive_signals
          chunk = @reader.read_nonblock(SIGNAL_CHUNK, exception: false)
          return unless chunk.is_a?(String)

          @signals += chunk.bytesize
          begin_stop unless @stopping
        end

        def begin_stop
          @stopping = true
          @roster.clear_restarts
          @deadline = now + @timeout
          @roster.pids.each { |pid| signal(TERM, pid) }
        end

        def kill_workers
          @roster.pids.each { |pid| signal(KILL, pid) }
        end

        def reap
          while (result = wait_any)
            pid, status = result
            member = @roster.remove(pid)
            worker_exited(member, status) if member
          end
        end

        def worker_exited(member, status)
          return stopped_exit(member, status) if @stopping

          @roster.record_exit(member.role, quick: now - member.started_at < QUICK_EXIT_SECONDS)
          return give_up if member.role == WEB && @roster.quick_exits(WEB) >= @max_quick_exits

          schedule_restart(member, status)
        end

        # Only a web worker that fails on stop makes the pool exit 1; a jobs process's job goes back to the queue.
        def stopped_exit(member, status)
          @failed = true if member.role == WEB && !status.success?
        end

        def schedule_restart(member, status)
          delay = restart_delay(@roster.quick_exits(member.role))
          @err.puts format(RESTART_MESSAGE, label: LABELS.fetch(member.role), pid: member.pid, status:, delay:)
          @roster.schedule_restart(member.role, now + delay)
        end

        # No delay after a process that served for a while; doubling ones while it keeps exiting right away.
        def restart_delay(quick_exits)
          return 0 if quick_exits.zero?

          steps = [quick_exits - 1, MAX_BACKOFF_STEPS].min
          [@first_restart_delay * (2**steps), @max_restart_delay].min
        end

        def give_up
          @err.puts format(GIVE_UP_MESSAGE, count: @roster.quick_exits(WEB), seconds: QUICK_EXIT_SECONDS)
          @failed = true
          begin_stop
        end

        def start_due_workers
          @roster.due_restarts(now).each { |role| start_worker(role) }
        end

        def start_worker(role)
          pid = @process.fork { exit!(run_worker(role)) }
          @roster.add(pid, role, now)
        end

        # Runs in the child, which must never return into the parent's code: exit! skips the at_exit hooks it
        # inherited (a test runner's, for one).
        def run_worker(role)
          Integer(@callables.fetch(role).call)
        rescue StandardError => e
          @err.puts "[boto] #{LABELS.fetch(role)} #{@process.pid} failed: #{e.message}"
          FAILURE
        ensure
          # exit! skips the flush at exit, so buffered output (the drain message) would be lost.
          [$stdout, $stderr, @err].each { |io| io.flush if io.respond_to?(:flush) }
        end

        # Signal handlers run in the trap context: they only write a byte. A forked worker inherits them, and
        # they do nothing there because the pid is not the owner's.
        def with_signals
          previous = SIGNALS.to_h { |name| [name, trap(name) { receive_signal if @process.pid == @owner }] }
          yield
        ensure
          previous&.each { |name, handler| trap(name, handler) }
        end

        def receive_signal
          @writer.write_nonblock(BYTE, exception: false)
        end

        # Only when run leaves early (an error): no worker may outlive the supervisor.
        def abandon_workers
          pids = @roster.pids
          pids.each { |pid| signal(KILL, pid) }
          pids.each { |pid| wait_quietly(pid) }
        end

        def signal(name, pid)
          @process.kill(name, pid)
        rescue Errno::ESRCH
          nil # already gone; reap collects its status
        end

        def wait_any
          @process.wait2(-1, Process::WNOHANG)
        rescue Errno::ECHILD
          nil
        end

        def wait_quietly(pid)
          @process.wait(pid)
        rescue Errno::ECHILD
          nil
        end

        def now = @clock.call
      end
    end
  end
end
