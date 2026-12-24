# frozen_string_literal: true

require "test_helper"

class CompilerAllocationTest < Minitest::Test
  ITERATIONS = 1000
  # The Compiler object, its buffer, the binds Array and the returned pair; nothing else per compile.
  MAX_ALLOCATIONS_PER_COMPILE = 4
  # YJIT compiles the path during the first rounds and can allocate one object of its own then.
  WARMUP_ROUNDS = 3
  # GC.stat counts the whole process, so a round can include a stray object that is not the compiler's.
  # The smallest round drops it, while an object more per compile shows in all of them.
  MEASURED_ROUNDS = 5

  def test_compile_allocates_only_its_own_objects_on_sqlite
    assert_compile_allocations(Boto::Orm::Dialects::Sqlite::INSTANCE)
  end

  def test_compile_allocates_only_its_own_objects_on_postgres
    assert_compile_allocations(Boto::Orm::Dialects::Postgres::INSTANCE)
  end

  private

  def assert_compile_allocations(dialect)
    query = Boto::Orm::Query.new(table: :orders, dialect: dialect)
                            .where(a: 1, b: nil, c: [2, 3], d: 4..9)
                            .order(:a)
                            .limit(10)
                            .offset(5)
    # The first call of the helper allocates one object of its own, and the first compile fills the caches: warm both.
    WARMUP_ROUNDS.times { allocations_during { compile_many(query) } }

    allocated = Array.new(MEASURED_ROUNDS) { allocations_during { compile_many(query) } }.min

    assert_operator allocated, :<=, ITERATIONS * MAX_ALLOCATIONS_PER_COMPILE
  end

  def compile_many(query)
    ITERATIONS.times { Boto::Orm::Query::Compiler.new(query).compile_select }
  end
end
