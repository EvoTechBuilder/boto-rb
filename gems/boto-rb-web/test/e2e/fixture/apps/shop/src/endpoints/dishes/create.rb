# frozen_string_literal: true

module Shop
  module Dishes
    # Fixture: saves a dish sent by the form. The name "taken" and the category "soldout" are refused with a 422
    # that names the field.
    class Create < Boto::Endpoint
      post "/dishes"
      body DishSchema
      returns SavedDishSchema

      def call(body:)
        refuse("name", "is taken") if body.name == "taken"
        refuse("category", "is sold out") if body.category == "soldout"

        { name: body.name }
      end

      private

      def refuse(param, message) = raise(Boto::Error::Unprocessable.new([{ param:, message: }]))
    end
  end
end
