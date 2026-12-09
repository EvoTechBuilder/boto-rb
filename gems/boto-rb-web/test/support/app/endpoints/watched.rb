# frozen_string_literal: true

require_relative "../schemas/page_schema"

module WebAppProject
  # Fixture: the endpoint of a watched view, which takes the id of the order.
  class Watched < Boto::Endpoint
    get "/watched/:id"
    returns PageSchema
    param :id, Integer

    def call(**) = {}
  end
end
