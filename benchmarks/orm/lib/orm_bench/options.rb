# frozen_string_literal: true

require "optparse"

module OrmBench
  # Command line of run.rb. Every default is printed by --help and written to the report.
  module Options
    PROFILES = %w[micro concurrency scalability sustained].freeze
    ORMS = %w[boto sequel activerecord].freeze
    DATASET_UNIT = 1000

    DEFAULTS = {
      profile: "micro", orms: ORMS, url: nil, pool: 10, concurrency: "fiber",
      iterations: 2000, warmup: 500, rounds: 5, bytes_sample: 200, operations: Operations::ALL.map(&:to_s),
      materialization: true, dataset: 10_000, datasets: [1_000, 10_000, 100_000, 1_000_000],
      workers: [10, 25, 50, 100], mixes: Operations::MIXES.keys.map(&:to_s), duration: nil, warmup_seconds: 3,
      interval: 5, out: nil, keep_schema: false
    }.freeze

    # Duration when --duration is not given: a concurrency point is short, a sustained run is the 1-minute step.
    DEFAULT_DURATION = { "concurrency" => 10, "sustained" => 60 }.freeze

    module_function

    def parse(argv, env: ENV)
      options = DEFAULTS.dup
      parser(options).parse!(argv)
      options[:url] ||= env.fetch("BOTO_BENCH_DATABASE_URL", Database::DEFAULT_URL)
      validate!(options)
    end

    def parser(options)
      OptionParser.new do |opts|
        opts.banner = "Usage: bundle exec ruby run.rb [options]"
        opts.on("--profile NAME", "#{PROFILES.join(', ')} or all") { options[:profile] = it }
        opts.on("--orms LIST", Array, "default #{ORMS.join(',')}") { options[:orms] = it }
        opts.on("--operations LIST", Array, "micro/scalability: #{Operations::ALL.join(',')}") { options[:operations] = it }
        opts.on("--[no-]materialization", "micro: measure the where_100 stages") { options[:materialization] = it }
        opts.on("--iterations N", Integer, "calls per pass (micro, scalability)") { options[:iterations] = it }
        opts.on("--warmup N", Integer, "warmup calls per operation") { options[:warmup] = it }
        opts.on("--rounds N", Integer, "timed rounds per operation") { options[:rounds] = it }
        opts.on("--bytes-sample N", Integer, "calls traced for allocated bytes") { options[:bytes_sample] = it }
        opts.on("--dataset N", Integer, "rows for micro, concurrency and sustained") { options[:dataset] = it }
        opts.on("--datasets LIST", Array, "scalability sizes") { options[:datasets] = it.map { Integer(it) } }
        opts.on("--workers LIST", Array, "concurrency points; sustained uses the first") do |list|
          options[:workers] = list.map { Integer(it) }
        end
        opts.on("--mixes LIST", Array, Operations::MIXES.keys.join(",")) { options[:mixes] = it }
        opts.on("--duration SECONDS", Integer, "per concurrency point / sustained run") { options[:duration] = it }
        opts.on("--warmup-seconds N", Integer, "load warmup, discarded") { options[:warmup_seconds] = it }
        opts.on("--interval SECONDS", Integer, "sustained sampling window") { options[:interval] = it }
        opts.on("--pool N", Integer, "connections per ORM pool") { options[:pool] = it }
        opts.on("--concurrency MODE", Workers::MODES.join("|")) { options[:concurrency] = it }
        opts.on("--database-url URL", "default $BOTO_BENCH_DATABASE_URL or the compose server") { options[:url] = it }
        opts.on("--out DIR", "report folder (default reports/<timestamp>)") { options[:out] = it }
        opts.on("--keep-schema", "leave the bench tables after the run") { options[:keep_schema] = true }
      end
    end

    def validate!(options)
      profiles = options[:profile] == "all" ? PROFILES : [options[:profile]]
      raise OptionParser::InvalidArgument, "--profile #{options[:profile]}" unless (profiles - PROFILES).empty?
      raise OptionParser::InvalidArgument, "--orms #{options[:orms].join(',')}" unless (options[:orms] - ORMS).empty?

      unknown = options[:operations] - Operations::ALL.map(&:to_s)
      raise OptionParser::InvalidArgument, "--operations #{unknown.join(',')}" unless unknown.empty?

      sizes = [options[:dataset], *options[:datasets]]
      unless sizes.all? { it.positive? && (it % DATASET_UNIT).zero? }
        raise OptionParser::InvalidArgument,
              "datasets must be multiples of #{DATASET_UNIT} (every where_1000 group is full)"
      end

      options.merge(profiles: profiles).freeze
    end
  end
end
