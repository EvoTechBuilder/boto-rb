# frozen_string_literal: true

class Tasks::Boards::Cards::Create < Boto::Endpoint
  post "/boards/:id/cards"
  param :id, Integer
  authorize { |principal, id:| Tasks::MembershipRepository.member?(board_id: id, account_id: principal[:sub]) }
  body Tasks::CardInputSchema
  returns Tasks::CardSchema

  def call(id:, body:)
    result = Tasks::Cards::Create.call(body, board_id: id)
    return result.value if result.success?

    unprocessable([{ param: "column_id", message: result.failure.message }])
  end
end
