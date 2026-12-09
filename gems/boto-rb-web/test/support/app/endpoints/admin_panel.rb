# frozen_string_literal: true

require_relative "../schemas/page_schema"

module WebAppProject
  # Fixture: the endpoint of a view in the admin layout.
  class AdminPanel < Boto::Endpoint
    get "/admin"
    returns PageSchema

    def call = {}
  end
end
