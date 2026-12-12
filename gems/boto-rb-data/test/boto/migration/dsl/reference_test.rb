# frozen_string_literal: true

require "test_helper"

class ReferenceTest < Minitest::Test
  def setup
    @pool = MemoryPool.open
  end

  def teardown
    @pool.disconnect
  end

  def test_explicit_type_is_the_foreign_key_type
    reference = Boto::Migration::Dsl::Reference.new(:category, type: :uuid)

    assert_equal({ type: "varchar(36)", null: false }, reference.foreign_key_options(@pool))
  end

  def test_unknown_type_is_refused
    error = assert_raises(ArgumentError) { Boto::Migration::Dsl::Reference.new(:category, type: :strng) }

    assert_includes error.message, "did you mean :string?"
  end
end
