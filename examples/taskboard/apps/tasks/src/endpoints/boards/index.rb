# frozen_string_literal: true

class Tasks::Boards::Index < Boto::Endpoint
  repositories :membership_repository, :board_repository
  get "/boards"
  returns [Tasks::BoardSchema]

  def call
    board_ids = membership_repository.where(account_id: principal[:sub]).map(&:board_id)
    board_repository.where(id: board_ids)
  end
end
