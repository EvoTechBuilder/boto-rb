# frozen_string_literal: true

require_relative "../schemas/page_schema"

module WebAppProject
  # Fixture: the endpoint of a view without any layout.
  class Bare < Boto::Endpoint
    get "/bare"
    returns PageSchema

    def call = {}
  end
end
