# frozen_string_literal: true

class Tasks::Accounts::Register < Boto::Operation
  repository :account_repository

  def call
    email = Tasks::Accounts::Email.normalize(input.email)
    return failure(:email_taken, "this email already has an account") if account_repository.exists?(email:)

    account_repository.create(name: input.name, email:, demo: false,
                                    password_digest: Boto::Security::Password.hash(input.password))
  end
end
