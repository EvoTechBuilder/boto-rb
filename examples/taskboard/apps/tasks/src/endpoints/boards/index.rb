# frozen_string_literal: true

class Tasks::Boards::Index < Boto::Endpoint
  get "/boards"
  returns [Tasks::BoardSchema]

  def call
    board_ids = Tasks::MembershipRepository.where(account_id: principal[:sub]).map(&:board_id)
    Tasks::BoardRepository.where(id: board_ids)
  end
end
