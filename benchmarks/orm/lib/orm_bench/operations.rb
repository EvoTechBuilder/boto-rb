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
    # Rows per call of insert_many, upsert_many and update_many.
    BATCH_SIZE = 100
    # Seeded score of row i is (i * STRIDE) % 1000. STRIDE % 1000 = 919 shares no factor with 1000, so 1000
    # consecutive ids hold every score 0..999 once: a whole group of bench_users sums to this.
    FULL_GROUP_SCORE_SUM = (0...1000).sum
    GROUP_SIZES = { where_20: 20, where_100: 100, where_1000: 1000 }.freeze
    READS = %i[find where_1 where_20 where_100 where_1000 first count values sum].freeze
    WRITES = %i[create update delete insert_many upsert_many update_many].freeze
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
      when :values then group_ids_input(spread)
      when :sum then Input.new(spread % (@dataset / 1000), FULL_GROUP_SCORE_SUM)
      when :create then create_input(index)
      when :update then update_input(index)
      when :insert_many then insert_many_input(index)
      when :upsert_many then upsert_many_input(index)
      when :update_many then update_many_input(index)
      else raise ArgumentError, "no inline input for #{name}"
      end
    end

    # The batch operations are checked by reading the rows back with pg: each ORM returns something else from a batch
    # (nil, a Result, a count), so the result is not compared.
    def valid?(name, result, input)
      case name
      when :find, :first then result&.id == input.expected
      when :where_1 then result.size == 1 && result.first.id == input.expected
      when *GROUP_SIZES.keys then result.size == input.expected
      when :count, :sum then result == input.expected
      when :values then result.sort == input.expected.to_a
      when :create then !result.id.nil? && result.email == input.expected
      when :update then result.score == input.expected
      when :insert_many, :upsert_many then @database.scores_by_email(input.expected.keys) == input.expected
      when :update_many then @database.scores_by_id(input.expected.keys) == input.expected
      when :delete then result == true
      end
    end

    private

    def id_input(spread) = ((spread % @dataset) + 1).then { Input.new(it, it) }

    # The ids of one group of 100 rows, as a Range: the expected rows of values.
    def group_ids_input(spread)
      group = spread % (@dataset / 100)
      Input.new(group, ((group * 100) + 1)..((group * 100) + 100))
    end

    # Reads only the batch, so workers on threads can build inputs at the same time; their indexes never repeat.
    def create_input(index)
      row = new_row(index)
      Input.new(row, row[:email])
    end

    def new_row(index)
      key = "#{Process.pid}-#{@batch}-#{index}"
      group = index % 1000
      { name: "new #{key}", email: "new-#{key}@example.com", score: group, g20: group, g100: group, g1000: group }
    end

    # Fresh rows: each call writes BATCH_SIZE new emails, expected as the score each one should have.
    def insert_many_input(index)
      rows = Array.new(BATCH_SIZE) { new_row((index * BATCH_SIZE) + it) }
      Input.new(rows, rows.to_h { [it[:email], it[:score]] })
    end

    # Seeded rows, so every row takes the conflict path and the table does not grow.
    def upsert_many_input(index)
      score = fresh_score(index)
      rows = Array.new(BATCH_SIZE) { seed_row(seed_id(index, it), score) }
      Input.new(rows, rows.to_h { [it[:email], score] })
    end

    def update_many_input(index)
      score = fresh_score(index)
      rows = Array.new(BATCH_SIZE) { { id: seed_id(index, it), score: score } }
      Input.new(rows, rows.to_h { [it[:id], score] })
    end

    # The ids of one batch never repeat (BATCH_SIZE is below UPDATE_ROWS); the batches cycle over the seeded rows.
    def seed_id(index, offset) = (((index * BATCH_SIZE) + offset) % Database::UPDATE_ROWS) + 1

    # Above any seeded score and new in every batch, so each batch changes the stored score.
    def fresh_score(index) = (@batch * UPDATE_BATCH_SPAN) + index

    # The row Database seeds for this id (name, email and groups), with the score the batch writes.
    def seed_row(id, score)
      group = id - 1
      { name: "seed #{id}", email: "seed#{id}@example.com", score: score,
        g20: group / 20, g100: group / 100, g1000: group / 1000 }
    end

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
