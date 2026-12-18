# frozen_string_literal: true

module OrmBench
  module Profiles
    # N workers running an operation mix for a fixed time, after a discarded warmup. Concurrency keeps every sample;
    # sustained (with interval:) summarizes one window at a time, so a 30-minute run does not hold every latency.
    class Load
      # Far apart enough that two workers never build the same input index.
      WORKER_STRIDE = 1_000_003
      SECONDS_PER_MINUTE = 60.0

      # Latencies per worker (no lock: each worker writes only its own buffer) and errors by class.
      class Recorder
        def initialize(workers)
          @buffers = Array.new(workers) { [] }
          @mutex = Mutex.new
          @errors = Hash.new(0)
          @messages = {}
        end

        def record(worker, seconds) = @buffers[worker] << seconds

        def error(exception)
          @mutex.synchronize do
            @errors[exception.class.name] += 1
            @messages[exception.class.name] ||= exception.message
          end
        end

        # Swaps every buffer out, one Array per worker. With threads a sample pushed during the swap can land in the
        # next window.
        def take = Array.new(@buffers.size) { |worker| @buffers[worker].tap { @buffers[worker] = [] } }

        def take_errors
          @mutex.synchronize do
            counts = @errors.dup
            @errors.clear
            { counts: counts, messages: @messages.dup }
          end
        end
      end

      def initialize(adapter:, operations:, config:)
        @adapter = adapter
        @operations = operations
        @config = config
      end

      def run
        phase(@config.fetch(:warmup_seconds), Recorder.new(workers))
        @config[:interval] ? sustained : concurrent
      end

      private

      def workers = @config.fetch(:workers)

      def concurrent
        recorder = Recorder.new(workers)
        measured(recorder) do
          per_worker = recorder.take
          samples = per_worker.flatten
          { ops: samples.size, latency: Stats.latency(samples), errors: recorder.take_errors,
            ops_per_worker: Stats.spread(per_worker.map(&:size)) }
        end
      end

      def sustained
        recorder = Recorder.new(workers)
        windows = []
        measured(recorder, sampler: ->(started, deadline) { sample(recorder, windows, started, deadline) }) do
          sustained_summary(windows)
        end
      end

      # Wraps the timed phase with the process readings and the throughput over its real elapsed time.
      def measured(recorder, sampler: nil)
        rss_before = Probe.rss_kb
        gc_before = Probe.gc_snapshot
        started = Probe.clock
        phase(@config.fetch(:duration), recorder, started:, sampler:)
        elapsed = Probe.clock - started
        gc = Probe.gc_delta(gc_before)
        result = yield
        result.merge(elapsed_s: elapsed.round(2), throughput: (result[:ops] / elapsed).round(1),
                     allocated_objects_per_op: (gc[:allocated_objects].to_f / [result[:ops], 1].max).round(1),
                     gc: gc.except(:allocated_objects), rss_kb: { before: rss_before, after: Probe.rss_kb })
      end

      def phase(seconds, recorder, started: Probe.clock, sampler: nil)
        deadline = started + seconds
        names = Operations::MIXES.fetch(@config.fetch(:mix).to_sym)
        @operations.new_batch
        extras = sampler ? [-> { sampler.call(started, deadline) }] : []
        Workers.run(workers, @config.fetch(:concurrency).to_sym, extras:) do |worker|
          work(worker, names, deadline, recorder)
        end
      end

      def work(worker, names, deadline, recorder)
        base = worker * WORKER_STRIDE
        sequence = 0
        while Probe.clock < deadline
          name = names[sequence % names.size]
          input = @operations.input(name, base + sequence)
          call(worker, name, input, recorder)
          sequence += 1
        end
      end

      def call(worker, name, input, recorder)
        started = Probe.clock
        @adapter.call(name, input.value)
        recorder.record(worker, Probe.clock - started)
      rescue StandardError => e
        recorder.error(e)
      end

      def sample(recorder, windows, started, deadline)
        window_start = started
        gc_before = Probe.gc_snapshot
        while (now = Probe.clock) < deadline
          sleep([@config.fetch(:interval), deadline - now].min)
          gc_before = record_window(recorder, windows, started, window_start, gc_before)
          window_start = Probe.clock
        end
      end

      def record_window(recorder, windows, started, window_start, gc_before)
        samples = recorder.take.flatten
        now = Probe.clock
        gc = Probe.gc_snapshot
        windows << { at_s: (now - started).round(1), seconds: (now - window_start).round(1), ops: samples.size,
                     throughput: (samples.size / (now - window_start)).round(1), latency: Stats.latency(samples),
                     errors: recorder.take_errors[:counts],
                     gc: Probe.gc_delta(gc_before, gc).except(:allocated_objects),
                     heap_live_slots: gc[:heap_live_slots], old_objects: gc[:old_objects], rss_kb: Probe.rss_kb }
        gc
      end

      # The run ends mid-window: a stub of under half an interval says nothing about the end and is left out.
      def sustained_summary(windows)
        first, last = windows.reject { it[:seconds] < @config.fetch(:interval) / 2.0 }.values_at(0, -1)
        { ops: windows.sum { it[:ops] }, windows: windows,
          errors: { counts: merged_errors(windows) },
          throughput_drift_percent: drift(first[:throughput], last[:throughput]),
          p99_first_ms: first[:latency][:p99], p99_last_ms: last[:latency][:p99],
          rss_growth_kb: last[:rss_kb] - first[:rss_kb],
          rss_slope_kb_per_min: Stats.slope(windows.map { [it[:at_s] / SECONDS_PER_MINUTE, it[:rss_kb]] }).round(1) }
      end

      def merged_errors(windows)
        windows.map { it[:errors] }.reduce({}) { |all, counts| all.merge(counts) { |_, a, b| a + b } }
      end

      def drift(from, to) = from.zero? ? 0.0 : ((to - from) / from * 100).round(2)
    end
  end
end
