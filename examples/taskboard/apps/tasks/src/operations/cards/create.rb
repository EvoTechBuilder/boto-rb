# frozen_string_literal: true

# A card goes to the end of its column. The event is published after the commit, never inside the transaction.
class Tasks::Cards::Create < Boto::Operation
  repositories :column_repository, :card_repository

  def initialize(input, board_id:)
    super(input)
    @board_id = board_id
  end

  def call
    return failure(:column_not_found, "no column of this board has this id") unless column_on_board?

    card, version = create_in_transaction
    announce(:card_created, card, version)
    card
  end

  private

  def column_on_board? = column_repository.exists?(id: input.column_id, board_id: @board_id)

  def create_in_transaction
    card_repository.transaction do
      position = card_repository.count(column_id: input.column_id)
      card = card_repository.create(board_id: @board_id, column_id: input.column_id, title: input.title,
                                          description: input.description, position:)
      [card, Tasks::Boards::Touch.call(@board_id)]
    end
  end

  def announce(event, card, version)
    publish(Tasks::Boards::Channel.for(@board_id), event, Tasks::CardSchema.serialize(card), id: version)
  end
end
