# frozen_string_literal: true

class Tasks::Boards::Cards::Move < Boto::Endpoint
  patch "/boards/:id/cards/:card_id/move"
  param :id, Integer
  param :card_id, Integer
  authorize { |principal, id:| Tasks::MembershipRepository.member?(board_id: id, account_id: principal[:sub]) }
  body Tasks::CardMoveInputSchema
  returns Tasks::CardSchema

  def call(id:, card_id:, body:)
    result = Tasks::Cards::Move.call(body, board_id: id, card_id:)
    return result.value if result.success?
    return not_found(result.failure.message) if result.failure.code == :card_not_found

    unprocessable([{ param: "column_id", message: result.failure.message }])
  end
end
