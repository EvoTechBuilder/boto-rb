# frozen_string_literal: true

class Tasks::Accounts::Create < Boto::Endpoint
  post "/accounts"
  skip :auth
  body Tasks::RegisterInputSchema
  returns Tasks::AccountSchema

  def call(body:)
    result = Tasks::Accounts::Register.call(body)
    return result.value if result.success?

    unprocessable([{ param: "email", message: result.failure.message }])
  end
end
