# frozen_string_literal: true

# The user of the session. Without a session the :auth plugin answers 401 before this runs.
class Kitchen::Me::Show < Boto::Endpoint
  repository :user_repository
  get "/me"
  returns Kitchen::UserSchema

  def call
    user = user_repository.find(principal[:user_id]) or not_found("the user of the session does not exist")

    { id: user.id, email: user.email, role: user.role }
  end
end
