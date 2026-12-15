# frozen_string_literal: true

module OrmBench
  module Profiles
    # Cost of each operation alone, single caller. Per operation: a cold call, a checked pass (results and query
    # count), warmup, an allocation pass, a bytes pass and the timed rounds. Inputs are built before every pass.
    class Micro
      VERIFY_CALLS = 50
      DRIVER_SQL = "SELECT id, name, email, score, g20, g100, g1000, created_at, updated_at " \
                   "FROM bench_users WHERE g100 = $1"

      def initialize(adapter:, operations:, config:, driver:)
        @adapter = adapter
        @operations = operations
        @config = config
        @driver = driver
      end

      def run
        { operations: @config.fetch(:operations).map { measure_operation(it.to_sym) },
          materialization: @config.fetch(:materialization) ? materialization : [] }
      end

      private

      def measure_operation(name)
        cold = cold_call(name)
        queries = verify(name)
        passes(name).merge(operation: name, cold_ms: cold, queries_per_op: queries)
      end

      # The first call of this operation in the process: code paths, statement caches and type maps still cold.
      def cold_call(name)
        input = @operations.inputs(name, 1).first
        started = Probe.clock
        @adapter.call(name, input.value)
        Stats.to_ms(Probe.clock - started)
      end

      def verify(name)
        @operations.inputs(name, VERIFY_CALLS).each do |input|
          result = @adapter.call(name, input.value)
          raise "#{@adapter.class::NAME} #{name}: wrong result for #{input.value.inspect}" unless
            @operations.valid?(name, result, input)
        end
        input = @operations.inputs(name, 1).first
        @adapter.count_queries { @adapter.call(name, input.value) }
      end

      def passes(name)
        call_all(@operations.inputs(name, @config.fetch(:warmup)), name)
        { allocations: allocations(name), timing: timing(name) }
      end

      def allocations(name, &call)
        call ||= ->(input) { @adapter.call(name, input.value) }
        count = @config.fetch(:iterations)
        inputs = prepared(name, count)
        before = Probe.gc_snapshot
        inputs.each(&call)
        objects = Probe.gc_delta(before)[:allocated_objects]
        traced = traced_bytes(prepared(name, [count, @config.fetch(:bytes_sample)].min), &call)
        { objects_per_op: (objects.to_f / count).round(2), bytes_per_op: traced[:bytes_per_op],
          traced_objects_per_op: traced[:objects_per_op] }
      end

      def traced_bytes(inputs, &)
        traced = Probe.allocated_bytes { inputs.each(&) }
        { bytes_per_op: (traced[:bytes].to_f / inputs.size).round(1),
          objects_per_op: (traced[:objects].to_f / inputs.size).round(2) }
      end

      def timing(name, &call)
        call ||= ->(input) { @adapter.call(name, input.value) }
        rounds = Array.new(@config.fetch(:rounds)) { timed_round(prepared(name, @config.fetch(:iterations)), call) }
        { latency: Stats.latency(rounds.flat_map { it[:samples] }),
          throughput: Stats.rounds(rounds.map { it[:throughput] }),
          gc_per_round: rounds.map { it[:gc] }, errors: rounds.sum { it[:errors] },
          first_error: rounds.filter_map { it[:first_error] }.first }
      end

      def timed_round(inputs, call)
        samples = Array.new(inputs.size)
        errors = 0
        first_error = nil
        gc_before = Probe.gc_snapshot
        started = Probe.clock
        inputs.each_with_index do |input, index|
          call_started = Probe.clock
          begin
            call.call(input)
          rescue StandardError => e
            errors += 1
            first_error ||= "#{e.class}: #{e.message}"
          end
          samples[index] = Probe.clock - call_started
        end
        elapsed = Probe.clock - started
        { samples: samples, throughput: inputs.size / elapsed, gc: Probe.gc_delta(gc_before).except(:allocated_objects),
          errors: errors, first_error: first_error }
      end

      def call_all(inputs, name) = inputs.each { @adapter.call(name, it.value) }

      def prepared(name, count) = @operations.inputs(name, count)

      # Same where_100 query at every depth; the deltas between stages are each layer's own cost. driver is the pg
      # gem alone (rows as Strings, no type casting), the floor under every ORM.
      def materialization
        [[:driver, ->(input) { @driver.exec_params(DRIVER_SQL, [input.value]).values }],
         *Adapters::Base::STAGES.map { |stage| [stage, ->(input) { @adapter.stage(stage, input.value) }] }]
          .map { |stage, call| measure_stage(stage, call) }
      end

      def measure_stage(stage, call)
        prepared(:where_100, @config.fetch(:warmup)).each(&call)
        { stage: stage, allocations: allocations(:where_100, &call), timing: timing(:where_100, &call) }
      end
    end
  end
end
