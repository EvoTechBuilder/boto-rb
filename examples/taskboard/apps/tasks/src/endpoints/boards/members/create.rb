# frozen_string_literal: true

class Tasks::Boards::Members::Create < Boto::Endpoint
  post "/boards/:id/members"
  param :id, Integer
  authorize { |principal, id:| Tasks::MembershipRepository.member?(board_id: id, account_id: principal[:sub]) }
  body Tasks::MemberInputSchema
  returns Tasks::AccountSchema

  def call(id:, body:)
    result = Tasks::Boards::AddMember.call(body, board_id: id)
    return result.value if result.success?

    unprocessable([{ param: "email", message: result.failure.message }])
  end
end
