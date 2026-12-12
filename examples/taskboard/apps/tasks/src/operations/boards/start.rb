# frozen_string_literal: true

class Tasks::Boards::Start < Boto::Operation
  repositories :board_repository, :membership_repository

  def initialize(input, account_id:)
    super(input)
    @account_id = account_id
  end

  # The board and its first membership are one unit: a board without a member would be unreachable.
  def call
    board_repository.transaction do
      board = board_repository.create(name: input.name)
      membership_repository.create(board_id: board.id, account_id: @account_id)
      board
    end
  end
end
