# frozen_string_literal: true

class Tasks::Boards::Create < Boto::Endpoint
  post "/boards"
  body Tasks::BoardInputSchema
  returns Tasks::BoardSchema

  def call(body:)
    Tasks::Boards::Start.call(body, account_id: principal[:sub]).value!
  end
end
