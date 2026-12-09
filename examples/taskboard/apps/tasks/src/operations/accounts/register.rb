# frozen_string_literal: true

class Tasks::Accounts::Register < Boto::Operation
  def call
    email = Tasks::Accounts::Email.normalize(input.email)
    return failure(:email_taken, "this email already has an account") if Tasks::AccountRepository.exists?(email:)

    Tasks::AccountRepository.create(name: input.name, email:, demo: false,
                                    password_digest: Boto::Security::Password.hash(input.password))
  end
end
