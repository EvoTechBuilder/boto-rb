# frozen_string_literal: true

module OrmBench
  # The operations every adapter implements, their inputs and how a result is checked. Inputs are built before a
  # measured pass, so the pass times only the ORM call.
  class Operations
    Input = Data.define(:value, :expected)

    # A prime that shares no factor with the dataset sizes (multiples of 1000): index * STRIDE spreads the reads
    # over the whole table instead of walking it in order.
    STRIDE = 7919
    # Larger than index / UPDATE_ROWS ever gets (indexes stay under 1e9), so batches never share a score.
    UPDATE_BATCH_SPAN = 100_000
    GROUP_SIZES = { where_20: 20, where_100: 100, where_1000: 1000 }.freeze
    READS = %i[find where_1 where_20 where_100 where_1000 first count].freeze
    WRITES = %i[create update delete].freeze
    ALL = (READS + WRITES).freeze
    # Concurrency mixes, chosen by index % size; delete is left out because it uses up the rows it needs.
    MIXES = {
      reads: %i[find where_20],
      writes: %i[create update],
      mixed: %i[find where_20 find where_20 find where_20 find where_20 update create]
    }.freeze

    def initialize(dataset:, database:)
      @dataset = dataset
      @database = database
      @batch = 0
    end

    # Inputs for one pass; delete seeds the rows it removes (with the pg gem, outside the measured pass). Each pass is
    # a new batch, so the emails create writes never repeat across passes.
    def inputs(name, count)
      new_batch
      return delete_inputs(count) if name == :delete

      Array.new(count) { input(name, it) }
    end

    def new_batch = @batch += 1

    def input(name, index)
      spread = index * STRIDE
      case name
      when :find then id_input(spread)
      when :where_1 then (spread % @dataset).succ.then { Input.new("user#{it}@example.com", it) }
      when *GROUP_SIZES.keys then Input.new(spread % (@dataset / GROUP_SIZES[name]), GROUP_SIZES[name])
      when :first then (spread % (@dataset / 100)).then { Input.new(it, (it * 100) + 1) }
      when :count then Input.new(spread % (@dataset / 1000), 1000)
      when :create then create_input(index)
      when :update then update_input(index)
      else raise ArgumentError, "no inline input for #{name}"
      end
    end

    def valid?(name, result, input)
      case name
      when :find, :first then result&.id == input.expected
      when :where_1 then result.size == 1 && result.first.id == input.expected
      when *GROUP_SIZES.keys then result.size == input.expected
      when :count then result == input.expected
      when :create then !result.id.nil? && result.email == input.expected
      when :update then result.score == input.expected
      when :delete then result == true
      end
    end

    private

    def id_input(spread) = ((spread % @dataset) + 1).then { Input.new(it, it) }

    # Reads only the batch, so workers on threads can build inputs at the same time; their indexes never repeat.
    def create_input(index)
      key = "#{Process.pid}-#{@batch}-#{index}"
      group = index % 1000
      Input.new({ name: "new #{key}", email: "new-#{key}@example.com", score: group, g20: group, g100: group,
                  g1000: group }, "new-#{key}@example.com")
    end

    # The new score always differs from the stored one (same row: another index or another batch), because
    # Sequel and ActiveRecord skip the UPDATE of an unchanged record while boto-rb-data always writes.
    def update_input(index)
      rows = Database::UPDATE_ROWS
      score = (@batch * UPDATE_BATCH_SPAN) + (index / rows)
      Input.new([(index % rows) + 1, score], score)
    end

    def delete_inputs(count)
      @database.seed_writes(count, "del#{Process.pid}x#{@batch}x").map { Input.new(it, true) }
    end
  end
end
