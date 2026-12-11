# frozen_string_literal: true

require_relative "form_helpers_dish"

# Fixture: a view whose form fields sit inside a component's content.
class ContentForm < Boto::View
  self.endpoint = FormHelpersFixture::Dish

  form :dish, FormHelpersFixture::Dish

  action def save; end
end
