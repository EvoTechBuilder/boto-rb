# frozen_string_literal: true

require "fileutils"
require "English"
require "json"
require "rbconfig"

module OrmBench
  # The parent process: prepares the database (timed apart), starts one child per ORM and measurement point, one at a
  # time, and writes the reports. It never loads an ORM itself.
  class Runner
    WORKER = File.expand_path("../../worker.rb", __dir__)
    SUSTAINED_MIX = "mixed"

    def initialize(options)
      @options = options
      @out = options[:out] || File.expand_path("../../reports/#{Time.now.strftime('%Y%m%d-%H%M%S')}", __dir__)
      @runs = []
      @preparation = []
    end

    def run
      FileUtils.mkdir_p(@out)
      @database = Database.new(@options[:url])
      @database.create_schema
      environment = Environment.collect(@database)
      @options[:profiles].each { send(:"run_#{it}") }
    ensure
      # Written even when a step fails, so the children already measured are not lost.
      Report.new(environment:, options: @options, preparation: @preparation, runs: @runs).write(@out) if environment
      @database&.drop_schema unless @options[:keep_schema]
      @database&.close
    end

    private

    def run_micro
      seed(@options[:dataset])
      each_orm { child("micro", it, micro_config(@options[:operations], @options[:materialization])) }
    end

    def run_scalability
      @options[:datasets].each do |size|
        seed(size)
        reads = @options[:operations] & Operations::READS.map(&:to_s)
        each_orm { child("scalability", it, micro_config(reads, false).merge(dataset: size)) }
      end
    end

    def run_concurrency
      seed(@options[:dataset])
      @options[:workers].product(@options[:mixes]).each do |workers, mix|
        each_orm { child("concurrency", it, load_config(workers, mix, nil)) }
      end
    end

    def run_sustained
      seed(@options[:dataset])
      each_orm { child("sustained", it, load_config(@options[:workers].first, SUSTAINED_MIX, @options[:interval])) }
    end

    def micro_config(operations, materialization)
      { kind: "micro", operations:, materialization:,
        **@options.slice(:iterations, :warmup, :rounds, :bytes_sample) }
    end

    def load_config(workers, mix, interval)
      { kind: "load", workers:, mix:, interval:, warmup_seconds: @options[:warmup_seconds],
        duration: @options[:duration] || Options::DEFAULT_DURATION.fetch(interval ? "sustained" : "concurrency") }
    end

    def each_orm(&) = @options[:orms].each(&)

    # The seed runs through the pg gem only, and its time is reported apart from every ORM measurement.
    def seed(size)
      return if @seeded == size

      started = Probe.clock
      @database.seed_users(size)
      @preparation << { dataset: size, seed_seconds: (Probe.clock - started).round(2) }
      @seeded = size
    end

    def child(profile, orm, config)
      @database.reset_writes
      config = config.merge(orm:, url: @options[:url], pool: @options[:pool], concurrency: @options[:concurrency],
                            dataset: config[:dataset] || @seeded)
      warn "[orm-bench] #{profile} #{orm} #{config.except(:url, :operations).to_json}"
      @runs << { profile:, orm:, config: config.except(:url), **spawn(config) }
    end

    # The child writes its JSON to a file, so nothing it prints to stdout can break the result.
    def spawn(config)
      input = File.join(@out, "child-#{@runs.size}.config.json")
      output = File.join(@out, "child-#{@runs.size}.result.json")
      File.write(input, JSON.generate(config))
      ok = system(RbConfig.ruby, WORKER, input, output)
      return JSON.parse(File.read(output), symbolize_names: true) if ok && File.exist?(output)

      { error: "child exited with #{$CHILD_STATUS.exitstatus}" }
    ensure
      FileUtils.rm_f([input, output])
    end
  end
end
