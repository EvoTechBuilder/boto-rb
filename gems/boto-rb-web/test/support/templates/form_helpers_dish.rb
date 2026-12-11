# frozen_string_literal: true

# Fixture: a view with a form whose template uses the form helpers.
module FormHelpersFixture
  class DishSchema < Boto::Schema
    field :name, String, max: 80
  end

  class Dish < Boto::Endpoint
    post "/dishes"
    body DishSchema
  end

  module Views
    class Dish < Boto::View
      self.endpoint = FormHelpersFixture::Dish

      form :dish, FormHelpersFixture::Dish

      action def save; end
    end
  end
end
