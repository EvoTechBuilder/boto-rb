# frozen_string_literal: true

# Only the cook advances an order. The body names the status the cook saw: a stale one answers 409.
class Kitchen::Orders::Advance < Boto::Endpoint
  post "/orders/:id/advance"
  param :id, Integer
  authorize { |principal| principal[:role] == Kitchen::User::COOK }
  body Kitchen::AdvanceInputSchema
  errors 403, 404, 409, 422
  returns Kitchen::OrderSchema

  def call(id:, body:)
    Kitchen::Orders::AdvanceStatus.call(id:, from: body.from, role: principal[:role])
  end
end
