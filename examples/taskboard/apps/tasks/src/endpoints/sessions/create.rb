# frozen_string_literal: true

class Tasks::Sessions::Create < Boto::Endpoint
  SESSION_SECONDS = 900

  post "/sessions"
  skip :auth
  rate_limit limit: 5, period: 60, key: :email
  body Tasks::LoginInputSchema
  returns Tasks::SessionSchema

  def call(body:)
    result = Tasks::Sessions::Open.call(body, demo_enabled: Tasks::Demo::Accounts.enabled?(app.env))
    unauthorized("invalid email or password") if result.failure?

    token = app.plugin(:auth).issue_token({ sub: result.value.id }, expires_in: SESSION_SECONDS)
    { token:, expires_in: SESSION_SECONDS }
  end
end
