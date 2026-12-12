# frozen_string_literal: true

require "test_helper"

class EntityMapperTest < Minitest::Test
  Pair = Data.define(:left, :right)

  def setup
    @mapper = Boto::Database::EntityMapper.new(Pair)
  end

  def test_build_takes_the_row_in_the_order_of_the_members
    assert_equal Pair.new(left: 1, right: 2), @mapper.build([1, 2])
  end

  def test_build_fails_when_the_row_has_fewer_values_than_members
    assert_raises(ArgumentError) { @mapper.build([1]) }
  end

  def test_index_of_gives_the_position_of_a_member_or_nil
    assert_equal 0, @mapper.index_of(:left)
    assert_equal 1, @mapper.index_of(:right)
    assert_nil @mapper.index_of(:extra)
  end

  def test_member_accepts_strings_and_rejects_unknown_names
    assert_equal :left, @mapper.member("left")
    assert_equal :right, @mapper.member(:right)

    error = assert_raises(ArgumentError) { @mapper.member("extra") }

    assert_equal %(unknown field "extra" for EntityMapperTest::Pair), error.message
  end

  def test_missing_columns_lists_the_members_without_a_column
    assert_equal [:right], @mapper.missing_columns([:left, :other])
    assert_empty @mapper.missing_columns([:left, :right])
  end
end
