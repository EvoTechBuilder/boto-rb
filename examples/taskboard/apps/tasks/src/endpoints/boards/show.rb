# frozen_string_literal: true

class Tasks::Boards::Show < Boto::Endpoint
  repository :board_repository
  get "/boards/:id"
  param :id, Integer
  authorize { |principal, id:| Tasks::MembershipRepository.member?(board_id: id, account_id: principal[:sub]) }
  returns Tasks::BoardSchema

  def call(id:)
    board_repository.find!(id)
  end
end
