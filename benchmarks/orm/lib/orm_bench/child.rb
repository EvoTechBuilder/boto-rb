# frozen_string_literal: true

module OrmBench
  # One ORM, one profile, in a process of its own: nothing loaded or warmed by another ORM leaks into the numbers.
  class Child
    ADAPTERS = {
      "boto" => %w[boto Boto],
      "sequel" => %w[sequel Sequel],
      "activerecord" => %w[active_record ActiveRecord]
    }.freeze

    def initialize(config)
      @config = config
    end

    def run
      adapter = build_adapter
      database = Database.new(@config.fetch(:url))
      connection = connect(adapter)
      operations = Operations.new(dataset: @config.fetch(:dataset), database: database)
      { adapter: adapter.metadata, yjit: yjit?, connection: connection,
        result: profile(adapter, operations) }
    ensure
      adapter&.disconnect
      database&.close
    end

    private

    def build_adapter
      file, name = ADAPTERS.fetch(@config.fetch(:orm))
      require_relative "adapters/#{file}"
      Adapters.const_get(name).new(url: @config.fetch(:url), pool: @config.fetch(:pool),
                                   concurrency: @config.fetch(:concurrency).to_sym)
    end

    # Setup (connect), the first statement (which may open the connection: ActiveRecord does it lazily) and a
    # statement on the connection already open, apart.
    def connect(adapter)
      setup = timed { adapter.connect }
      first = timed { adapter.ping }
      { setup_ms: setup, first_query_ms: first, warm_query_ms: timed { adapter.ping } }
    end

    def profile(adapter, operations)
      case @config.fetch(:kind)
      when "micro" then micro(adapter, operations)
      when "load" then Profiles::Load.new(adapter:, operations:, config: @config).run
      end
    end

    # The bare pg connection of the driver stage (the floor under every ORM).
    def micro(adapter, operations)
      driver = PG.connect(@config.fetch(:url))
      Profiles::Micro.new(adapter:, operations:, config: @config, driver:).run
    ensure
      driver&.close
    end

    def timed
      started = Probe.clock
      yield
      Stats.to_ms(Probe.clock - started)
    end

    def yjit? = defined?(RubyVM::YJIT) ? RubyVM::YJIT.enabled? : false
  end
end
