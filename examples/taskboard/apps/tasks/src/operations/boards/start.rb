# frozen_string_literal: true

class Tasks::Boards::Start < Boto::Operation
  def initialize(input, account_id:)
    super(input)
    @account_id = account_id
  end

  # The board and its first membership are one unit: a board without a member would be unreachable.
  def call
    Tasks::BoardRepository.transaction do
      board = Tasks::BoardRepository.create(name: input.name)
      Tasks::MembershipRepository.create(board_id: board.id, account_id: @account_id)
      board
    end
  end
end
