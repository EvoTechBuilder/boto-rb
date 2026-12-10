# frozen_string_literal: true

# The columns of a board in order, each with its cards in order. The stream sends it first, then the events after it.
class Tasks::Boards::Snapshot
  def self.call(board_id)
    cards = Tasks::CardRepository.where(board_id:, order: %i[position id]).group_by(&:column_id)
    columns = Tasks::ColumnRepository.where(board_id:, order: %i[position id])
    { columns: columns.map { |column| column_state(column, cards.fetch(column.id, [])) } }
  end

  def self.column_state(column, cards)
    { id: column.id, name: column.name, position: column.position, cards: cards.map { Tasks::CardSchema.serialize(_1) } }
  end
  private_class_method :column_state
end
