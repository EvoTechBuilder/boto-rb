# frozen_string_literal: true

class Kitchen::Demo::Index < Boto::Endpoint
  get "/demo"
  skip :auth
  returns [Kitchen::DemoAccessSchema]

  def call
    not_found unless Kitchen::Demo::Accounts.enabled?(app.env)

    Kitchen::Demo::Accounts.all
  end
end
