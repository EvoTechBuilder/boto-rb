# frozen_string_literal: true

class Tasks::Accounts::ChangePassword < Boto::Operation
  def initialize(input, account_id:)
    super(input)
    @account_id = account_id
  end

  def call
    account = Tasks::AccountRepository.find(@account_id)
    return failure(:unknown_account) unless account
    return failure(:demo_account, "demo accounts cannot change the password") if account.demo
    return failure(:wrong_password, "the current password is wrong") unless Boto::Security::Password.verify(input.current_password, account.password_digest)

    Tasks::AccountRepository.update(account.id, password_digest: Boto::Security::Password.hash(input.new_password))
  end
end
