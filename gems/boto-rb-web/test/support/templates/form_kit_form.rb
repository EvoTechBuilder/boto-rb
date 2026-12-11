# frozen_string_literal: true

# Fixture: a view with a form whose fields are drawn by form kit components.
module FormKitFixture
  class Schema < Boto::Schema
    field :name, String, max: 80
    field :quantity, Integer, min: 1, required: false
  end

  class Create < Boto::Endpoint
    post "/kits"
    body Schema
  end

  class Form < Boto::View
    self.endpoint = FormKitFixture::Create

    form :kit, FormKitFixture::Create

    action def save; end
  end
end
