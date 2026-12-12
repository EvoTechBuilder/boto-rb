# frozen_string_literal: true

require "test_helper"

module InstanceMethodsTestShop
  Card = Data.define(:id, :board_id, :title, :status, :deadline)

  class CardRepository < Boto::Repository
    entity Card
    table :cards

    def search(board_id:, text:) = where(board_id:, title: text).map(&:id)

    def open_count(board_id) = query.where(board_id:, status: "open").count

    def overdue(now:) = query.where(query[:deadline] < now).order(:id).all.map(&:id)

    def each_card(board_id, &) = where(board_id:).each(&)

    def title_in_transaction(id) = transaction { find!(id).title }

    def self.legacy_open_count(board_id) = query.where(board_id:, status: "open").count

    private

    def secret_title(id) = find!(id).title
  end

  class ArchiveRepository < CardRepository
    entity Card
    table :cards

    def archived_count = query.where(status: "archived").count
  end

  class CallShape < Boto::Repository
    entity Card
    table :cards

    def fixed(value) = value
    def keyword(value:, &) = yield(value)
    def self.classic(value) = value
    def self.classic_keyword(value:, &) = yield(value)
  end
end

class InstanceMethodsTest < Minitest::Test
  REPO = InstanceMethodsTestShop::CardRepository
  ARCHIVE = InstanceMethodsTestShop::ArchiveRepository
  SEED = [
    [1, "Fix login", "open", 5],
    [1, "Write docs", "done", 20],
    [1, "Fix bug", "open", 3],
    [2, "Fix bug", "open", 1]
  ].freeze

  def setup
    @pool = MemoryPool.open(
      "CREATE TABLE cards (id INTEGER PRIMARY KEY, board_id INTEGER NOT NULL, title VARCHAR(255) NOT NULL, " \
      "status VARCHAR(20) NOT NULL, deadline INTEGER NOT NULL)"
    )
    SEED.each { @pool.execute("INSERT INTO cards (board_id, title, status, deadline) VALUES (?, ?, ?, ?)", _1) }
    Boto::Database::Connections.register(InstanceMethodsTestShop, @pool)
    REPO.prepare!(@pool)
    ARCHIVE.prepare!(@pool)
  end

  def teardown
    Boto::Database::Connections.unregister(InstanceMethodsTestShop)
    @pool.disconnect
  end

  def test_positional_argument_reaches_the_instance_method_through_the_class
    assert_equal 2, REPO.open_count(1)
  end

  def test_keyword_arguments_reach_the_instance_method_through_the_class
    assert_equal [1, 3, 4], REPO.overdue(now: 10)
    assert_equal [3], REPO.search(board_id: 1, text: "Fix bug")
  end

  def test_block_reaches_the_instance_method_through_the_class
    titles = []

    REPO.each_card(1) { titles << _1.title }

    assert_equal ["Fix login", "Write docs", "Fix bug"], titles
  end

  def test_query_where_and_transaction_work_inside_instance_methods
    assert_equal "Write docs", REPO.title_in_transaction(2)
  end

  def test_def_self_methods_keep_working_and_can_use_query
    assert_equal 2, REPO.legacy_open_count(1)
  end

  def test_private_instance_methods_are_not_callable_through_the_class
    assert_raises(NoMethodError) { REPO.secret_title(1) }
    refute_respond_to REPO, :secret_title
  end

  def test_query_stays_private_on_the_class
    assert_raises(NoMethodError) { REPO.query }
  end

  def test_finders_still_exist_for_each_member
    assert_equal 3, REPO.find_by_title("Fix bug").id
  end

  def test_each_repository_has_one_frozen_shared_instance
    shared = REPO.send(:shared_instance)

    assert_instance_of REPO, shared
    assert_predicate shared, :frozen?
    assert_same shared, REPO.send(:shared_instance)
    refute_same shared, ARCHIVE.send(:shared_instance)
  end

  def test_public_method_named_like_a_repository_method_is_refused
    error = assert_raises(ArgumentError) { Class.new(Boto::Repository) { def find(id) = id } }
    assert_match(/clashes with the repository's own find: rename the method/, error.message)

    assert_raises(ArgumentError) { Class.new(Boto::Repository) { def statements = nil } }
  end

  def test_subclass_inherits_instance_methods_and_runs_them_on_its_own_instance
    assert_equal 2, ARCHIVE.open_count(1)
    assert_equal 0, ARCHIVE.archived_count
    assert_instance_of ARCHIVE, ARCHIVE.send(:shared_instance)
  end
end

class InstanceMethodsAllocationTest < Minitest::Test
  SHAPE = InstanceMethodsTestShop::CallShape
  CALLS = 1_000
  WARMUP_ROUNDS = 3
  # The measuring itself allocates a couple of objects per round, so the totals of two identical loops can differ
  # by that much: the delegator adds nothing per call, and anything above this means a real extra allocation.
  NOISE_OBJECTS = 2

  def test_delegated_positional_call_allocates_as_much_as_a_class_method
    assert_operator allocations { SHAPE.fixed(1) } - allocations { SHAPE.classic(1) }, :<=, NOISE_OBJECTS
  end

  def test_delegated_keyword_and_block_call_allocates_as_much_as_a_class_method
    delegated = allocations { SHAPE.keyword(value: 1) { _1 } }
    classic = allocations { SHAPE.classic_keyword(value: 1) { _1 } }

    assert_operator delegated - classic, :<=, NOISE_OBJECTS
  end

  private

  # The block runs CALLS times per round. Warm-up rounds run first, so the measured calls are the steady state.
  def allocations
    WARMUP_ROUNDS.times { CALLS.times { yield } }
    before = GC.stat(:total_allocated_objects)
    CALLS.times { yield }
    GC.stat(:total_allocated_objects) - before
  end
end
