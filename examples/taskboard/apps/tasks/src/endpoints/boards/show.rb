# frozen_string_literal: true

class Tasks::Boards::Show < Boto::Endpoint
  get "/boards/:id"
  param :id, Integer
  authorize { |principal, id:| Tasks::MembershipRepository.member?(board_id: id, account_id: principal[:sub]) }
  returns Tasks::BoardSchema

  def call(id:)
    Tasks::BoardRepository.find!(id)
  end
end
