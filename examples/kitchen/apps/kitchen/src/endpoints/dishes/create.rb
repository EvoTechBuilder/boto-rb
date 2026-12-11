# frozen_string_literal: true

# Only the cook adds a dish to the menu; the body schema already checked every field.
class Kitchen::Dishes::Create < Boto::Endpoint
  post "/dishes"
  status 201
  authorize { |principal| principal[:role] == Kitchen::User::COOK }
  body Kitchen::DishInputSchema
  errors 403, 422
  returns Kitchen::DishSchema

  def call(body:)
    Kitchen::DishRepository.create(name: body.name, station: body.station, price: body.price,
                                   prep_minutes: body.prep_minutes)
  end
end
