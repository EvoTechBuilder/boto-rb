# frozen_string_literal: true

module Boto
  module CLI
    # Forks the workers that serve in production and supervises them. A worker that exits on its own is replaced;
    # on TERM or INT every worker is asked to drain, and the ones still running after the timeout are killed.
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

      def initialize(count:, timeout:, err:, process: Process, clock: MONOTONIC_CLOCK)
        @count = count
        @timeout = timeout
        @err = err
        @process = process
        @clock = clock
        @reader, @writer = IO.pipe
        @pids = []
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
        if @stopping
          @failed ||= !status.success?
        else
          # shortcut: sem proteção contra reinício em laço (worker que morre no boot); adicionar backoff se aparecer.
          @err.puts "[boto] worker #{pid} exited (#{status}), starting another"
          start_worker
        end
      end

      def start_worker
        pid = @process.fork { exit!(run_worker) }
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
