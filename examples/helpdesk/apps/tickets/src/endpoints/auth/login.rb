# frozen_string_literal: true

class Tickets::Auth::Login < Boto::Endpoint
  TOKEN_SECONDS = 900

  post "/auth/login"
  skip :auth
  # Five attempts per email in a minute: guessing a password for one account is slow, as the operation is.
  rate_limit limit: 5, period: 60, key: :email
  body Tickets::LoginInputSchema
  returns Tickets::SessionSchema

  def call(body:)
    result = Tickets::Sessions::Open.call(body, demo_enabled: Tickets::Demo::Accounts.enabled?(app.env))
    unauthorized("invalid email or password") if result.failure?

    user = result.value
    token = app.plugin(:auth).issue_token({ sub: user.id, role: user.role }, expires_in: TOKEN_SECONDS)
    { token:, expires_in: TOKEN_SECONDS }
  end
end
