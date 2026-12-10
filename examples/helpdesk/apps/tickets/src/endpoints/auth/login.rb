# frozen_string_literal: true

class Tickets::Auth::Login < Boto::Endpoint
  post "/auth/login"
  skip :auth
  # Five attempts per email in a minute: guessing a password for one account is slow, as the operation is.
  rate_limit limit: 5, period: 60, key: :email
  sets_cookie :refresh_token, path: "/auth", same_site: :strict, http_only: true
  body Tickets::LoginInputSchema
  returns Tickets::SessionSchema

  def call(body:)
    result = Tickets::Sessions::Open.call(body, demo_enabled: Tickets::Demo::Accounts.enabled?(app.env))
    unauthorized("invalid email or password") if result.failure?

    user = result.value
    refresh = Tickets::Sessions::Issue.call({ user_id: user.id, family: nil, now: Time.now }).value
    set_cookie :refresh_token, refresh, max_age: Tickets::Sessions::Lifetimes::REFRESH_SECONDS
    { token: Tickets::Access::Session.access_token(user, auth: app.plugin(:auth)),
      expires_in: Tickets::Sessions::Lifetimes::ACCESS_SECONDS }
  end
end
