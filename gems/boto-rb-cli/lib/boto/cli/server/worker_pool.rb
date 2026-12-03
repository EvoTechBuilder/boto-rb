# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # Forks the workers that serve in production and supervises them. A worker that exits on its own is replaced;
      # on TERM or INT every worker is asked to drain, and the ones still running after the timeout are killed.
      # A worker that exits soon after it started (a boot that fails, a crash on every request) is replaced after a
      # growing delay, and after MAX_QUICK_EXITS in a row the pool stops with status 1 instead of forking in a loop.
      # It has its own supervisor on purpose: async-container sends INT before TERM, which would cut the drain short.
      class WorkerPool
        SIGNALS = %w[TERM INT].freeze
        TERM = "TERM"
        KILL = "KILL"
        POLL_INTERVAL = 0.1
        SIGNAL_CHUNK = 64
        BYTE = "x"
        SUCCESS = 0
        FAILURE = 1
        MONOTONIC_CLOCK = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
        # A worker that lived less than this counts as a quick exit.
        QUICK_EXIT_SECONDS = 10
        FIRST_RESTART_DELAY = 0.5
        MAX_RESTART_DELAY = 30
        MAX_QUICK_EXITS = 10
        RESTART_MESSAGE = "[boto] worker %<pid>s exited (%<status>s), starting another in %<delay>ss"
        GIVE_UP_MESSAGE = "[boto] %<count>s workers exited within %<seconds>ss of starting; stopping. " \
                          "Check the error above: the boot or every request is failing"

        def initialize(count:, timeout:, err:, process: Process, clock: MONOTONIC_CLOCK,
                       first_restart_delay: FIRST_RESTART_DELAY, max_quick_exits: MAX_QUICK_EXITS)
          @count = count
          @first_restart_delay = first_restart_delay
          @max_quick_exits = max_quick_exits
          @timeout = timeout
          @err = err
          @process = process
          @clock = clock
          @reader, @writer = IO.pipe
          @pids = []
          @started_at = {}
          @restarts = []
          @quick_exits = 0
          @signals = 0
          @stopping = false
          @failed = false
        end

        # Same as a signal from the terminal, for code that is not a signal handler. Call it from any thread.
        def stop
          @writer.write_nonblock(BYTE, exception: false)
        end

        # Runs the block in each worker and returns the supervisor's status: 0 when every worker drained, 1 otherwise.
        # Single use: the pipes are closed at the end.
        def run(&worker)
          @owner = @process.pid
          @worker = worker
          with_signals do
            @count.times { start_worker }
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
            return exit_status if @stopping && @pids.empty?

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
          @restarts.clear
          @deadline = now + @timeout
          @pids.each { |pid| signal(TERM, pid) }
        end

        def kill_workers
          @pids.each { |pid| signal(KILL, pid) }
        end

        def reap
          while (result = wait_any)
            pid, status = result
            worker_exited(pid, status) if @pids.delete(pid)
          end
        end

        def worker_exited(pid, status)
          lived = now - @started_at.delete(pid)
          return @failed ||= !status.success? if @stopping

          @quick_exits = lived < QUICK_EXIT_SECONDS ? @quick_exits + 1 : 0
          return give_up if @quick_exits >= @max_quick_exits

          delay = restart_delay
          @err.puts format(RESTART_MESSAGE, pid: pid, status: status, delay: delay)
          @restarts << now + delay
        end

        # No delay after a worker that served for a while; doubling ones while workers keep exiting right away.
        def restart_delay
          return 0 if @quick_exits.zero?

          [@first_restart_delay * (2**(@quick_exits - 1)), MAX_RESTART_DELAY].min
        end

        def give_up
          @err.puts format(GIVE_UP_MESSAGE, count: @quick_exits, seconds: QUICK_EXIT_SECONDS)
          @failed = true
          begin_stop
        end

        def start_due_workers
          due, @restarts = @restarts.partition { |at| at <= now }
          due.each { start_worker }
        end

        def start_worker
          pid = @process.fork { exit!(run_worker) }
          @started_at[pid] = now
          @pids << pid
        end

        # Runs in the child, which must never return into the parent's code: exit! skips the at_exit hooks it
        # inherited (a test runner's, for one).
        def run_worker
          Integer(@worker.call)
        rescue StandardError => error
          @err.puts "[boto] worker #{@process.pid} failed: #{error.message}"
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
          @pids.each { |pid| signal(KILL, pid) }
          @pids.each { |pid| wait_quietly(pid) }
          @pids.clear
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
