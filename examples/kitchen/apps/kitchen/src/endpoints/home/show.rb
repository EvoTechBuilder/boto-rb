# frozen_string_literal: true

# Where the login lands: the cook goes to the board, the waiter to a new order.
class Kitchen::Home::Show < Boto::Endpoint
  get "/"
  redirects

  def call
    principal[:role] == Kitchen::User::COOK ? redirect_to("/board") : redirect_to("/orders/new")
  end
end
