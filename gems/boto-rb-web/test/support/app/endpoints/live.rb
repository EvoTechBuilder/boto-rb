# frozen_string_literal: true

require_relative "../schemas/page_schema"

module WebAppProject
  # Fixture: the endpoint of the live view, which takes the id of the order.
  class Live < Boto::Endpoint
    get "/live/:id"
    returns PageSchema
    param :id, Integer

    def call(**) = {}
  end
end
