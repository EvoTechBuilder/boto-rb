# frozen_string_literal: true

class Kitchen::Logout::Create < Boto::Endpoint
  post "/logout"
  skip :auth
  redirects

  def call
    env["rack.session"].clear
    redirect_to("/login")
  end
end
