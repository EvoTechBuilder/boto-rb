# frozen_string_literal: true

class Tasks::Boards::Columns::Create < Boto::Endpoint
  repository :column_repository
  post "/boards/:id/columns"
  param :id, Integer
  authorize { |principal, id:| Tasks::MembershipRepository.member?(board_id: id, account_id: principal[:sub]) }
  body Tasks::ColumnInputSchema
  returns Tasks::ColumnSchema

  def call(id:, body:)
    position = column_repository.count(board_id: id)
    column_repository.create(board_id: id, name: body.name, position:)
  end
end
