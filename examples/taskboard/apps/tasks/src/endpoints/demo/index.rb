# frozen_string_literal: true

class Tasks::Demo::Index < Boto::Endpoint
  get "/demo"
  skip :auth
  returns [Tasks::DemoAccessSchema]

  def call
    not_found unless Tasks::Demo::Accounts.enabled?(app.env)

    Tasks::Demo::Accounts.all
  end
end
