# frozen_string_literal: true

class Tickets::Auth::Refresh < Boto::Endpoint
  post "/auth/refresh"
  skip :auth
  cookie :refresh_token
  sets_cookie :refresh_token, path: "/auth", same_site: :strict, http_only: true
  # No limit of its own: a key from the params would be one bucket for every caller, so the project's limit per
  # client IP (config/plugins.rb) is the one that counts here.
  returns Tickets::SessionSchema

  def call
    result = Tickets::Sessions::Rotate.call({ token: get_cookie(:refresh_token), now: Time.now })
    return renew(result.value) if result.success?

    delete_cookie :refresh_token
    unauthorized("refresh token is not valid")
  end

  private

  def renew(rotated)
    set_cookie :refresh_token, rotated[:refresh_token], max_age: Tickets::Sessions::Lifetimes::REFRESH_SECONDS
    { token: Tickets::Access::Session.access_token(rotated[:user], auth: app.plugin(:auth)),
      expires_in: Tickets::Sessions::Lifetimes::ACCESS_SECONDS }
  end
end
