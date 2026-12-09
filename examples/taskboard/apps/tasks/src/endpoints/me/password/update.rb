# frozen_string_literal: true

class Tasks::Me::Password::Update < Boto::Endpoint
  patch "/me/password"
  body Tasks::PasswordChangeInputSchema
  status 204

  def call(body:)
    result = Tasks::Accounts::ChangePassword.call(body, account_id: principal[:sub])
    return if result.success?

    unauthorized if result.failure.code == :unknown_account
    param = result.failure.code == :demo_account ? "account" : "current_password"
    unprocessable([{ param:, message: result.failure.message }])
  end
end
