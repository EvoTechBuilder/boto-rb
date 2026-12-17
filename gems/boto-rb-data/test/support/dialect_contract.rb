# frozen_string_literal: true

# Cases both dialects share; the including test defines `dialect` and `mark`, the character it quotes names with.
module DialectContract
  CALLS_PER_MEASURE = 1000
  WARMUP_CALLS = 3

  def test_quote_table
    {
      order: "#{mark}order#{mark}",
      "order" => "#{mark}order#{mark}",
      "a#{mark}b" => "#{mark}a#{mark}#{mark}b#{mark}",
      :"a#{mark}b" => "#{mark}a#{mark}#{mark}b#{mark}"
    }.each { |identifier, expected| assert_equal expected, dialect.quote(identifier), identifier.inspect }
  end

  def test_quote_returns_a_frozen_string_and_the_same_object_on_the_second_call
    first = dialect.quote(:order)

    assert_predicate first, :frozen?
    assert_same first, dialect.quote(:order)
  end

  def test_savepoint_names_are_quoted
    assert_equal "SAVEPOINT #{mark}my point#{mark}", dialect.savepoint_sql("my point")
    assert_equal "RELEASE SAVEPOINT #{mark}my point#{mark}", dialect.release_savepoint_sql("my point")
    assert_equal "ROLLBACK TO SAVEPOINT #{mark}my point#{mark}", dialect.rollback_to_savepoint_sql("my point")
  end

  def test_escape_like_escapes_the_backslash_first
    assert_equal "50\\%\\_off\\\\x", dialect.escape_like("50%_off\\x")
  end

  def test_unknown_isolation_level_lists_the_valid_ones
    error = assert_raises(ArgumentError) { dialect.isolation_sql(:snapshot) }

    assert_includes error.message, "read_committed, repeatable_read, serializable"
  end

  def test_placeholder_rejects_an_index_below_one
    assert_raises(ArgumentError) { dialect.placeholder(0) }
  end

  def test_quote_of_a_known_identifier_allocates_nothing
    dialect.quote(:order)

    assert_no_allocations { dialect.quote(:order) }
  end

  def test_placeholder_up_to_the_limit_allocates_nothing
    indexes = (1..Boto::Orm::Dialects::Postgres::PLACEHOLDER_LIMIT).to_a

    assert_no_allocations { indexes.each { dialect.placeholder(it) } }
  end

  def test_quote_past_the_cache_limit_quotes_without_storing
    fresh = dialect.class.new
    Boto::Orm::Dialects::Common::QUOTE_CACHE_LIMIT.times { fresh.quote("t#{it}") }

    assert_equal "#{mark}over#{mark}", fresh.quote("over")
    assert_operator allocations_during { fresh.quote("over") }, :>, 0
  end

  private

  # The first run of a measurement allocates a little on its own (as in the telemetry collector test), so warm it.
  def assert_no_allocations(&call)
    WARMUP_CALLS.times { allocations_of_calls(call) }

    assert_equal 0, allocations_of_calls(call)
  end

  def allocations_of_calls(call)
    allocations_during { CALLS_PER_MEASURE.times { call.call } }
  end
end
