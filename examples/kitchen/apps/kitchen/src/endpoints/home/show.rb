# frozen_string_literal: true

# Where the root lands: the cook goes to the board, the waiter to a new order, and a visitor without a session to the
# login. It skips :auth, which would answer 401, so it reads the session's user itself, as the auth scheme does.
class Kitchen::Home::Show < Boto::Endpoint
  repository :user_repository
  get "/"
  skip :auth
  redirects

  def call
    user = session_user
    return redirect_to("/login") if user.nil?

    user.role == Kitchen::User::COOK ? redirect_to("/board") : redirect_to("/orders/new")
  end

  private

  def session_user
    id = env["rack.session"]&.[](Kitchen::Middlewares::Auth::SessionUser::USER_KEY)
    id && user_repository.find(id)
  end
end
