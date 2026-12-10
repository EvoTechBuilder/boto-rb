# frozen_string_literal: true

class Tickets::Demo::Index < Boto::Endpoint
  get "/demo"
  skip :auth
  returns [Tickets::DemoAccessSchema]

  def call
    not_found unless Tickets::Demo::Accounts.enabled?(app.env)

    Tickets::Demo::Accounts.all
  end
end
