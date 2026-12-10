# frozen_string_literal: true

# The page of the login: the demo accounts. The view mounts this return; its CSRF token comes from the request.
class Kitchen::Login::Show < Boto::Endpoint
  get "/login"
  skip :auth
  param :failed, Boto::Boolean, default: false
  returns Kitchen::LoginPageSchema

  # failed: the view reads it to say the last try did not sign in.
  def call(failed:) = { demo: Kitchen::Demo::Accounts.listed(app.env) }
end
