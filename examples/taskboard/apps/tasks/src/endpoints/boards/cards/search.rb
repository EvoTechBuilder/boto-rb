# frozen_string_literal: true

class Tasks::Boards::Cards::Search < Boto::Endpoint
  query "/boards/:id/cards/search"
  param :id, Integer
  authorize { |principal, id:| Tasks::MembershipRepository.member?(board_id: id, account_id: principal[:sub]) }
  body Tasks::CardSearchInputSchema
  returns [Tasks::CardSchema]

  def call(id:, body:)
    Tasks::CardRepository.search(board_id: id, text: body.text, column_id: body.column_id)
  end
end
