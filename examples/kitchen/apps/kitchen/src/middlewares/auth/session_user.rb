# frozen_string_literal: true

# The user of the session cookie. :sessions has already read it into env, so the scheme only looks the user up.
class Kitchen::Middlewares::Auth::SessionUser < Boto::Authentication
  USER_KEY = "user_id"

  def authenticate(env)
    id = env["rack.session"]&.[](USER_KEY)
    return if id.nil?

    user = Kitchen::UserRepository.find(id)
    return if user.nil?

    { user_id: user.id, role: user.role }.freeze
  end
end
