# frozen_string_literal: true

class Tasks::Boards::AddMember < Boto::Operation
  repositories :account_repository, :membership_repository

  def initialize(input, board_id:)
    super(input)
    @board_id = board_id
  end

  def call
    account = account_repository.find_by(:email, Tasks::Accounts::Email.normalize(input.email))
    return failure(:account_not_found, "no account has this email") unless account
    return account if membership_repository.member?(board_id: @board_id, account_id: account.id)

    membership_repository.create(board_id: @board_id, account_id: account.id)
    account
  end
end
