# frozen_string_literal: true

# Moves a card to a position of a column of the same board and renumbers the cards of both columns, in one transaction.
class Tasks::Cards::Move < Boto::Operation
  repositories :card_repository, :column_repository

  def initialize(input, board_id:, card_id:)
    super(input)
    @board_id = board_id
    @card_id = card_id
  end

  def call
    card = card_repository.find(@card_id)
    return failure(:card_not_found, "no card of this board has this id") unless card && card.board_id == @board_id
    return failure(:column_not_found, "no column of this board has this id") unless column_on_board?

    moved, version = card_repository.transaction { move_in_transaction(card) }
    announce(moved, version)
    moved
  end

  private

  def column_on_board? = column_repository.exists?(id: input.column_id, board_id: @board_id)

  def move_in_transaction(card)
    rest = cards_in(input.column_id).reject { _1.id == card.id }
    index = input.position.clamp(0, rest.size)
    rest.insert(index, card).each_with_index { |item, position| write(item, position, input.column_id) }
    renumber_source(card) if card.column_id != input.column_id
    [card_repository.find!(card.id), Tasks::Boards::Touch.call(@board_id)]
  end

  # The cards left in the column the card came from close the gap it leaves.
  def renumber_source(card)
    cards_in(card.column_id).reject { _1.id == card.id }.each_with_index do |item, position|
      write(item, position, card.column_id)
    end
  end

  def cards_in(column_id) = card_repository.where(column_id:, order: %i[position id])

  def write(item, position, column_id)
    return if item.position == position && item.column_id == column_id

    card_repository.update(item.id, position:, column_id:)
  end

  def announce(card, version)
    publish(Tasks::Boards::Channel.for(@board_id), :card_moved, Tasks::CardSchema.serialize(card), id: version)
  end
end
