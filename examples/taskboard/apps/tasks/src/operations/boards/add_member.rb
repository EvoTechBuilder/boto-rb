# frozen_string_literal: true

class Tasks::Boards::AddMember < Boto::Operation
  def initialize(input, board_id:)
    super(input)
    @board_id = board_id
  end

  def call
    account = Tasks::AccountRepository.find_by(:email, Tasks::Accounts::Email.normalize(input.email))
    return failure(:account_not_found, "no account has this email") unless account
    return account if Tasks::MembershipRepository.member?(board_id: @board_id, account_id: account.id)

    Tasks::MembershipRepository.create(board_id: @board_id, account_id: account.id)
    account
  end
end
