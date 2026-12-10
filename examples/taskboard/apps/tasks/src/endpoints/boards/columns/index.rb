# frozen_string_literal: true

class Tasks::Boards::Columns::Index < Boto::Endpoint
  get "/boards/:id/columns"
  param :id, Integer
  authorize { |principal, id:| Tasks::MembershipRepository.member?(board_id: id, account_id: principal[:sub]) }
  returns Tasks::BoardStateSchema

  def call(id:) = Tasks::Boards::Snapshot.call(id)
end
