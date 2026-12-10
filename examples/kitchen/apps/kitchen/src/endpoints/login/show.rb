# frozen_string_literal: true

# The page of the login: the token of its form and the demo accounts. The view mounts this return.
class Kitchen::Login::Show < Boto::Endpoint
  get "/login"
  skip :auth
  param :failed, Boto::Boolean, default: false
  returns Kitchen::LoginPageSchema

  # failed: the view reads it to say the last try did not sign in.
  def call(failed:) = { csrf_token: Boto::Plugins::Csrf.token(env), demo: Kitchen::Demo::Accounts.listed(app.env) }
end
