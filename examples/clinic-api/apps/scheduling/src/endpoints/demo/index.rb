# frozen_string_literal: true

class Scheduling::Demo::Index < Boto::Endpoint
  get "/demo"
  skip :auth
  returns [Scheduling::DemoAccessSchema]

  def call
    not_found unless Scheduling::Demo::Accounts.enabled?(app.env)

    Scheduling::Demo::Accounts.all
  end
end
