# frozen_string_literal: true

# The form of the login posts here natively. A right password keeps the user's id in the session cookie and goes to
# the kitchen; a wrong one goes back to the page, the same for an unknown email. Five tries a minute per email.
class Kitchen::Login::Create < Boto::Endpoint
  post "/login"
  skip :auth
  rate_limit limit: 5, period: 60, key: :email
  body Kitchen::LoginInputSchema, form: true
  redirects

  HOME = "/"
  FAILED = "/login?failed=true"

  def call(body:)
    result = Kitchen::Login::Authenticate.call(body, demo_enabled: Kitchen::Demo::Accounts.enabled?(app.env))
    return redirect_to(FAILED) if result.failure?

    env["rack.session"][Kitchen::Middlewares::Auth::SessionUser::USER_KEY] = result.value.id
    redirect_to(HOME)
  end
end
