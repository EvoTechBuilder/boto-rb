# frozen_string_literal: true

module Shop
  module Dishes
    # Fixture: saves a dish sent by the form. The name "taken" is refused with a 422 that names the name field.
    class Create < Boto::Endpoint
      post "/dishes"
      body DishSchema
      returns SavedDishSchema

      def call(body:)
        raise Boto::Error::Unprocessable.new([{ param: "name", message: "is taken" }]) if body.name == "taken"

        { name: body.name }
      end
    end
  end
end
