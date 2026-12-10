# frozen_string_literal: true

class Scheduling::Admin::Sessions::Create < Boto::Endpoint
  SESSION_SECONDS = 3600

  post "/admin/sessions"
  skip :auth
  rate_limit limit: 5, period: 60, key: :email
  body Scheduling::Admin::LoginInputSchema
  returns Scheduling::Admin::SessionSchema

  def call(body:)
    result = Scheduling::Admin::Sessions::Open.call(body, demo_enabled: Scheduling::Demo::Accounts.enabled?(app.env))
    unauthorized("invalid email or password") if result.failure?

    token = app.plugin(:auth).issue_token({ sub: result.value.id, role: "admin" }, expires_in: SESSION_SECONDS,
                                                                                   strategy: :admin)
    { token:, expires_in: SESSION_SECONDS }
  end
end
