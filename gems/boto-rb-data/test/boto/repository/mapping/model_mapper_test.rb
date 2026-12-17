# frozen_string_literal: true

require "test_helper"

# A row is copied only when a conversion changes a value: PostgreSQL already returns a Time for a timestamp, so its
# frozen row goes to restore as it is, while SQLite's timestamp text is converted on a copy.
class ModelMapperTest < Minitest::Test
  class Visit < Boto::Model
    field :seen_at, Time
  end

  SEEN_AT = Time.utc(2026, 12, 17, 10, 0, 0)
  # A copy per row would allocate at least one Array per call; the measure itself may count one stray object.
  CALLS = 100

  def setup
    @mapper = Boto::Repository::Mapping::ModelMapper.new(Visit, Visit.input_names.to_a + %i[id])
  end

  def test_a_row_already_in_the_field_types_is_not_copied
    row = row_with(SEEN_AT)

    assert_same SEEN_AT, @mapper.build(row).seen_at
    assert_operator allocations_of_conversion(row), :<, CALLS / 10
  end

  def test_a_row_with_text_is_converted_on_a_copy
    row = row_with("2026-12-17 10:00:00 UTC")

    assert_equal SEEN_AT, @mapper.build(row).seen_at
    assert_equal "2026-12-17 10:00:00 UTC", row[@mapper.members.index(:seen_at)]
  end

  private

  def row_with(seen_at)
    @mapper.members.map { |member| member == :seen_at ? seen_at : default_for(member) }.freeze
  end

  def default_for(member)
    member == :id ? 1 : SEEN_AT
  end

  def allocations_of_conversion(row)
    @mapper.__send__(:converted, row)
    allocations_during { CALLS.times { @mapper.__send__(:converted, row) } }
  end
end
