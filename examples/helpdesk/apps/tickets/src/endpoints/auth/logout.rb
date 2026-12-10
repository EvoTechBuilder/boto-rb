# frozen_string_literal: true

# Ends the session of the refresh cookie. Answers 204 even without a cookie, so a logout never reveals a session.
class Tickets::Auth::Logout < Boto::Endpoint
  post "/auth/logout"
  skip :auth
  cookie :refresh_token
  sets_cookie :refresh_token, path: "/auth", same_site: :strict, http_only: true

  def call
    Tickets::Sessions::Revoke.call({ token: get_cookie(:refresh_token), now: Time.now })
    delete_cookie :refresh_token
    nil
  end
end
